unit RpcProtocol;

{$mode objfpc}{$H+}{$J-}

interface

uses fpjson;

function RpcVersionSupportsJson(const Version: string): Boolean;
function ToJsonRpcRequest(const LegacyRequest: TJSONObject): TJSONObject;
function FromJsonRpcResult(const ModernResult: TJSONObject): TJSONObject;
function JsonRpcErrorMessage(const Reply: TJSONObject): string;

implementation

uses SysUtils;

const
  // Keys read by the existing UI in camelCase. All other legacy keys use
  // kebab-case. The protocol layer keeps this compatibility in one place.
  CamelKeys =
    '|activityDate|addedDate|announceResponse|announceState|bandwidthPriority|' +
    'bytesCompleted|clientName|corruptEver|dateCreated|doneDate|downloadDir|' +
    'downloadedBytes|downloadedEver|downloadLimit|downloadLimited|' +
    'errorString|etaIdle|fileStats|filesAdded|flagStr|hashString|' +
    'hasAnnounced|haveUnchecked|haveValid|honorsSessionLimits|isFinished|' +
    'isPrivate|isStalled|lastAnnounceResult|lastAnnounceSucceeded|leecherCount|' +
    'leftUntilDone|magnetLink|maxConnectedPeers|metadataPercentComplete|' +
    'nextAnnounceTime|peersGettingFromUs|peersSendingToUs|pieceCount|' +
    'pieceSize|percentComplete|percentDone|queuePosition|rateDownload|rateToClient|rateToPeer|' +
    'rateUpload|recheckProgress|secondsActive|secondsDownloading|' +
    'secondsSeeding|seederCount|seedIdleLimit|seedIdleMode|seedRatioLimit|' +
    'seedRatioLimited|seedRatioMode|sizeWhenDone|totalSize|trackerList|' +
    'trackerStats|uploadedBytes|uploadedEver|uploadLimit|uploadLimited|' +
    'uploadRatio|';

function RpcVersionSupportsJson(const Version: string): Boolean;
var
  Major: Integer;
  Dot: SizeInt;
begin
  Dot:=Pos('.', Version);
  Result:=(Dot > 1) and TryStrToInt(Copy(Version, 1, Dot - 1), Major)
    and (Major >= 6);
end;

function ToSnakeCase(const Name: string): string;
var
  i: SizeInt;
begin
  if Name = 'cache-size-mb' then
    exit('cache_size_mib');
  Result:='';
  for i:=1 to Length(Name) do
    if Name[i] = '-' then
      Result:=Result + '_'
    else if Name[i] in ['A'..'Z'] then
      Result:=Result + '_' + LowerCase(Name[i])
    else
      Result:=Result + Name[i];
end;

function ToCamelCase(const Name: string): string;
var
  i: SizeInt;
  UpperNext: Boolean;
begin
  Result:='';
  UpperNext:=False;
  for i:=1 to Length(Name) do
    if Name[i] = '_' then
      UpperNext:=True
    else begin
      if UpperNext then
        Result:=Result + UpCase(Name[i])
      else
        Result:=Result + Name[i];
      UpperNext:=False;
    end;
end;

function ToLegacyName(const Name: string): string;
var
  Camel: string;
begin
  if Name = 'cache_size_mib' then
    exit('cache-size-mb');
  Camel:=ToCamelCase(Name);
  if Pos('|' + Camel + '|', CamelKeys) > 0 then
    Result:=Camel
  else
    Result:=StringReplace(Name, '_', '-', [rfReplaceAll]);
end;

function ModernValue(const Value: TJSONData; const ParentKey: string): TJSONData;
var
  SourceObject, TargetObject: TJSONObject;
  SourceArray, TargetArray: TJSONArray;
  i: Integer;
  Key: string;
begin
  if Value is TJSONObject then begin
    SourceObject:=TJSONObject(Value);
    TargetObject:=TJSONObject.Create;
    for i:=0 to SourceObject.Count - 1 do begin
      Key:=SourceObject.Names[i];
      TargetObject.Add(ToSnakeCase(Key), ModernValue(SourceObject.Items[i], Key));
    end;
    Result:=TargetObject;
  end
  else if Value is TJSONArray then begin
    SourceArray:=TJSONArray(Value);
    TargetArray:=TJSONArray.Create;
    for i:=0 to SourceArray.Count - 1 do
      if (ParentKey = 'fields') and (SourceArray.Items[i].JSONType = jtString) then
        TargetArray.Add(ToSnakeCase(SourceArray.Strings[i]))
      else
        TargetArray.Add(ModernValue(SourceArray.Items[i], ''));
    Result:=TargetArray;
  end
  else if (ParentKey = 'encryption') and (Value.JSONType = jtString)
    and (Value.AsString = 'tolerated') then
    Result:=TJSONString.Create('allowed')
  else
    Result:=Value.Clone;
end;

function ToJsonRpcRequest(const LegacyRequest: TJSONObject): TJSONObject;
var
  Arguments: TJSONData;
begin
  Result:=TJSONObject.Create;
  try
    Result.Add('jsonrpc', '2.0');
    Result.Add('id', 1);
    Result.Add('method', ToSnakeCase(LegacyRequest.Strings['method']));
    Arguments:=LegacyRequest.Find('arguments');
    if Arguments is TJSONObject then
      Result.Add('params', ModernValue(Arguments, ''))
    else
      Result.Add('params', TJSONObject.Create);
  except
    Result.Free;
    raise;
  end;
end;

function LegacyValue(const Value: TJSONData; const ParentKey: string): TJSONData;
var
  SourceObject, TargetObject: TJSONObject;
  SourceArray, TargetArray, Header, Row, ConvertedRow: TJSONArray;
  i, j: Integer;
  Key: string;
begin
  if Value is TJSONObject then begin
    SourceObject:=TJSONObject(Value);
    TargetObject:=TJSONObject.Create;
    for i:=0 to SourceObject.Count - 1 do begin
      Key:=SourceObject.Names[i];
      if ((Key = 'speed_limit_down') or (Key = 'speed_limit_up')) and
        (SourceObject.Items[i].JSONType = jtNumber) then
        TargetObject.Add(ToLegacyName(Key), Round(SourceObject.Items[i].AsFloat))
      else
        TargetObject.Add(ToLegacyName(Key), LegacyValue(SourceObject.Items[i], Key));
      // Session settings use download-dir; torrent details use downloadDir.
      if Key = 'download_dir' then
        TargetObject.Add('download-dir', SourceObject.Items[i].Clone);
    end;
    Result:=TargetObject;
  end
  else if Value is TJSONArray then begin
    SourceArray:=TJSONArray(Value);
    TargetArray:=TJSONArray.Create;
    if (ParentKey = 'torrents') and (SourceArray.Count > 0) and
      (SourceArray.Items[0] is TJSONArray) then begin
      Header:=SourceArray.Arrays[0];
      TargetArray.Add(LegacyValue(Header, 'torrent_fields'));
      for i:=1 to SourceArray.Count - 1 do begin
        Row:=SourceArray.Arrays[i];
        ConvertedRow:=TJSONArray.Create;
        for j:=0 to Row.Count - 1 do
          if j < Header.Count then
            ConvertedRow.Add(LegacyValue(Row.Items[j], Header.Strings[j]))
          else
            ConvertedRow.Add(LegacyValue(Row.Items[j], ''));
        TargetArray.Add(ConvertedRow);
      end;
      Result:=TargetArray;
      exit;
    end;
    for i:=0 to SourceArray.Count - 1 do
      if (ParentKey = 'torrent_fields') and
        (SourceArray.Items[i].JSONType = jtString) then
        TargetArray.Add(ToLegacyName(SourceArray.Strings[i]))
      else if (ParentKey = 'wanted') and (SourceArray.Items[i].JSONType = jtBoolean) then
        TargetArray.Add(Ord(SourceArray.Booleans[i]))
      else
        TargetArray.Add(LegacyValue(SourceArray.Items[i], ''));
    Result:=TargetArray;
  end
  else if (ParentKey = 'encryption') and (Value.JSONType = jtString)
    and (Value.AsString = 'allowed') then
    Result:=TJSONString.Create('tolerated')
  else
    Result:=Value.Clone;
end;

function FromJsonRpcResult(const ModernResult: TJSONObject): TJSONObject;
begin
  Result:=TJSONObject(LegacyValue(ModernResult, ''));
end;

function JsonRpcErrorMessage(const Reply: TJSONObject): string;
var
  ErrorData, Details: TJSONObject;
begin
  Result:='Unknown RPC error.';
  ErrorData:=Reply.Find('error') as TJSONObject;
  if ErrorData = nil then
    exit;
  if ErrorData.IndexOfName('message') >= 0 then
    Result:=ErrorData.Strings['message'];
  Details:=ErrorData.Find('data') as TJSONObject;
  if (Details <> nil) and (Details.IndexOfName('error_string') >= 0)
    and (Details.Strings['error_string'] <> '') then
    Result:=Result + ': ' + Details.Strings['error_string'];
end;

end.
