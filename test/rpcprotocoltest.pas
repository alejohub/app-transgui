unit RpcProtocolTest;

{$mode objfpc}{$H+}{$J-}

interface

uses fpcunit, testregistry;

type
  TRpcProtocolTest = class(TTestCase)
  published
    procedure ConvertsRequestWithoutArguments;
    procedure ConvertsEmptyResult;
    procedure ConvertsLegacyRequest;
    procedure ConvertsRenamedSessionSettings;
    procedure AcceptsFloatingSpeedLimitFromTransmission410;
    procedure ConvertsModernResponse;
    procedure ConvertsTableFieldNames;
    procedure ReportsModernError;
  end;

implementation

uses fpjson, jsonparser, RpcProtocol;

procedure TRpcProtocolTest.ConvertsRequestWithoutArguments;
var
  Source, Converted: TJSONObject;
begin
  Source:=GetJSON('{"method":"session-stats"}') as TJSONObject;
  try
    Converted:=ToJsonRpcRequest(Source);
    try
      AssertEquals('2.0', Converted.Strings['jsonrpc']);
      AssertEquals('session_stats', Converted.Strings['method']);
      AssertEquals(1, Converted.Integers['id']);
      AssertEquals(0, Converted.Objects['params'].Count);
    finally
      Converted.Free;
    end;
  finally
    Source.Free;
  end;
end;

procedure TRpcProtocolTest.ConvertsEmptyResult;
var
  Source, Converted: TJSONObject;
begin
  Source:=GetJSON('{}') as TJSONObject;
  try
    Converted:=FromJsonRpcResult(Source);
    try
      AssertEquals(0, Converted.Count);
    finally
      Converted.Free;
    end;
  finally
    Source.Free;
  end;
end;

procedure TRpcProtocolTest.ConvertsLegacyRequest;
var
  Source, Converted: TJSONObject;
begin
  Source:=GetJSON('{"method":"torrent-get","arguments":{' +
    '"fields":["downloadDir","rateDownload","wanted"],"ids":[7]}}') as TJSONObject;
  try
    Converted:=ToJsonRpcRequest(Source);
    try
      AssertEquals('2.0', Converted.Strings['jsonrpc']);
      AssertEquals('torrent_get', Converted.Strings['method']);
      AssertEquals(1, Converted.Integers['id']);
      AssertEquals('download_dir', Converted.Objects['params'].Arrays['fields'].Strings[0]);
      AssertEquals('rate_download', Converted.Objects['params'].Arrays['fields'].Strings[1]);
      AssertEquals(7, Converted.Objects['params'].Arrays['ids'].Integers[0]);
      AssertEquals(-1, Converted.IndexOfName('arguments'));
    finally
      Converted.Free;
    end;
  finally
    Source.Free;
  end;
end;

procedure TRpcProtocolTest.ConvertsModernResponse;
var
  Source, Converted, Torrent: TJSONObject;
begin
  Source:=GetJSON('{"download_dir":"C:/downloads","rpc_version":18,' +
    '"torrents":[{"download_dir":"C:/data","rate_download":123,' +
    '"tracker_stats":[{"seeder_count":5}],"wanted":[true,false]}]}') as TJSONObject;
  try
    Converted:=FromJsonRpcResult(Source);
    try
      AssertEquals('C:/downloads', Converted.Strings['download-dir']);
      AssertEquals(18, Converted.Integers['rpc-version']);
      Torrent:=Converted.Arrays['torrents'].Objects[0];
      AssertEquals('C:/data', Torrent.Strings['downloadDir']);
      AssertEquals(123, Torrent.Integers['rateDownload']);
      AssertEquals(5, Torrent.Arrays['trackerStats'].Objects[0].Integers['seederCount']);
      AssertEquals(1, Torrent.Arrays['wanted'].Integers[0]);
      AssertEquals(0, Torrent.Arrays['wanted'].Integers[1]);
    finally
      Converted.Free;
    end;
  finally
    Source.Free;
  end;
end;

procedure TRpcProtocolTest.ConvertsRenamedSessionSettings;
var
  Source, Converted: TJSONObject;
begin
  Source:=GetJSON('{"method":"session-set","arguments":{' +
    '"cache-size-mb":64,"encryption":"tolerated"}}') as TJSONObject;
  try
    Converted:=ToJsonRpcRequest(Source);
    try
      AssertEquals(64, Converted.Objects['params'].Integers['cache_size_mib']);
      AssertEquals('allowed', Converted.Objects['params'].Strings['encryption']);
    finally
      Converted.Free;
    end;
  finally
    Source.Free;
  end;
  Source:=GetJSON('{"cache_size_mib":64,"encryption":"allowed"}') as TJSONObject;
  try
    Converted:=FromJsonRpcResult(Source);
    try
      AssertEquals(64, Converted.Integers['cache-size-mb']);
      AssertEquals('tolerated', Converted.Strings['encryption']);
    finally
      Converted.Free;
    end;
  finally
    Source.Free;
  end;
end;

procedure TRpcProtocolTest.ReportsModernError;
var
  Reply: TJSONObject;
begin
  Reply:=GetJSON('{"error":{"code":7,"message":"Backend error",' +
    '"data":{"error_string":"No response"}}}') as TJSONObject;
  try
    AssertEquals('Backend error: No response', JsonRpcErrorMessage(Reply));
  finally
    Reply.Free;
  end;
end;

procedure TRpcProtocolTest.ConvertsTableFieldNames;
var
  Source, Converted: TJSONObject;
begin
  Source:=GetJSON('{"torrents":[["download_dir","rate_download","wanted"],' +
    '["C:/data",123,[true,false]]]}') as TJSONObject;
  try
    Converted:=FromJsonRpcResult(Source);
    try
      AssertEquals('downloadDir', Converted.Arrays['torrents'].Arrays[0].Strings[0]);
      AssertEquals('rateDownload', Converted.Arrays['torrents'].Arrays[0].Strings[1]);
      AssertEquals(123, Converted.Arrays['torrents'].Arrays[1].Integers[1]);
      AssertEquals(1, Converted.Arrays['torrents'].Arrays[1].Arrays[2].Integers[0]);
      AssertEquals(0, Converted.Arrays['torrents'].Arrays[1].Arrays[2].Integers[1]);
    finally
      Converted.Free;
    end;
  finally
    Source.Free;
  end;
end;

procedure TRpcProtocolTest.AcceptsFloatingSpeedLimitFromTransmission410;
var
  Source, Converted: TJSONObject;
begin
  Source:=GetJSON('{"speed_limit_down":10.5,"speed_limit_up":7.0}') as TJSONObject;
  try
    Converted:=FromJsonRpcResult(Source);
    try
      AssertEquals(10, Converted.Integers['speed-limit-down']);
      AssertEquals(7, Converted.Integers['speed-limit-up']);
    finally
      Converted.Free;
    end;
  finally
    Source.Free;
  end;
end;

initialization
  RegisterTest(TRpcProtocolTest);

end.
