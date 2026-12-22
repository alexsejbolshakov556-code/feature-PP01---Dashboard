program FuelDesk;
{$mode objfpc}{$H+}{$codepage utf8}

uses
  {$ifdef unix}cthreads, cwstring,{$endif}
  {$ifdef windows}Windows, ShellApi,{$endif}
  Classes, SysUtils, fphttpserver, fpjson, jsonparser, Production, Checks;

type
  TDashboard = class(TFPHTTPServer)
  private
    BrowserOpened: Boolean;
    procedure Ready(Sender: TObject);
  protected
    procedure HandleRequest(var Req: TFPHTTPConnectionRequest;
      var Res: TFPHTTPConnectionResponse); override;
  public
    procedure Run;
  end;

procedure LoadExample;
var F: TFileStream; S: string; Rows: TJSONArray;
begin
  F:=TFileStream.Create('examples'+PathDelim+'demo.csv',fmOpenRead or fmShareDenyWrite);
  try
    SetLength(S,F.Size);
    if Length(S)>0 then F.ReadBuffer(S[1],Length(S));
  finally
    F.Free;
  end;
  Rows:=ReadCSV(S);
  try
    ImportRows(Rows,'Демонстрационные данные');
  finally
    Rows.Free;
  end;
end;

// Запрос содержит текст CSV или массив строк первого листа Excel.
procedure LoadTable(const Body: string);
var Doc: TJSONData; Obj: TJSONObject; Table: TJSONArray; Title: string;
begin
  if Length(Body)>20*1024*1024 then raise EInput.Create('Слишком много данных.');
  Doc:=GetJSON(Body);
  try
    Obj:=Doc as TJSONObject;
    Title:=Obj.Get('name','');
    if Obj.Find('csv')<>nil then
    begin
      Table:=ReadCSV(Obj.Strings['csv']);
      try
        ImportRows(Table,Title);
      finally
        Table.Free;
      end;
    end
    else ImportRows(Obj.Arrays['rows'],Title);
  finally
    Doc.Free;
  end;
end;

procedure TDashboard.HandleRequest(var Req: TFPHTTPConnectionRequest;
  var Res: TFPHTTPConnectionResponse);
var Path: string; Report: TJSONObject;

  procedure SendFile(const Name, Mime: string);
  begin
    Res.ContentType:=Mime;
    Res.ContentStream:=TFileStream.Create(Name,fmOpenRead or fmShareDenyWrite);
    Res.FreeContentStream:=True;
  end;

  procedure Fail(Code: Integer; const MessageText: string);
  begin
    Res.Code:=Code;
    Res.ContentType:='text/plain; charset=utf-8';
    Res.Content:=MessageText;
  end;

begin
  Res.CustomHeaders.Values['Cache-Control']:='no-store';
  Res.CustomHeaders.Values['X-Frame-Options']:='DENY';
  if Req.Host<>'127.0.0.1:'+IntToStr(Port) then
  begin
    Fail(403,'Недопустимый адрес.');
    Exit;
  end;
  Path:=Req.PathInfo;
  if Path='' then Path:='/';
  try
    if Req.Method='POST' then
    begin
      if Req.GetCustomHeader('X-FuelDesk')<>'1' then Fail(403,'Запрос отклонён.')
      else if Path='/import' then LoadTable(Req.Content)
      else if Path='/demo' then LoadExample
      else Fail(404,'Страница не найдена.');
      if Res.Code=200 then Res.Content:='OK';
      Exit;
    end;
    // Разрешены только файлы интерфейса. База не выдаётся через браузер.
    case Path of
      '/': SendFile('index.html','text/html; charset=utf-8');
      '/static/style.css': SendFile('static/style.css','text/css; charset=utf-8');
      '/static/dashboard.js': SendFile('static/dashboard.js','application/javascript; charset=utf-8');
      '/lib/exceljs.min.js': SendFile('lib/exceljs.min.js','application/javascript');
      '/data':
        begin
          Report:=GetReport(Req.QueryFields.Values['start'],Req.QueryFields.Values['end']);
          try
            Res.ContentType:='application/json; charset=utf-8';
            Res.Content:=Report.AsJSON;
          finally
            Report.Free;
          end;
        end;
    else
      Fail(404,'Страница не найдена.');
    end;
  except
    on E: EInput do Fail(400,E.Message);
    on E: Exception do
    begin
      WriteLn(E.ClassName,': ',E.Message);
      Fail(500,'Ошибка обработки. Проверьте файл и доступ к папке программы.');
    end;
  end;
end;

procedure TDashboard.Ready(Sender: TObject);
var URL: string;
begin
  if BrowserOpened then Exit;
  BrowserOpened:=True;
  URL:='http://127.0.0.1:'+IntToStr(Port)+'/';
  Writeln('FuelDesk | ',URL);
  Writeln('Keep this window open. Press Ctrl+C to stop.');
  Flush(Output);
  {$ifdef windows}
  if ParamStr(1)<>'--no-browser' then
    ShellExecuteA(0,'open',PAnsiChar(URL),nil,nil,SW_SHOWNORMAL);
  {$endif}
end;

procedure TDashboard.Run;
begin
  Address:='127.0.0.1';
  Port:=18637;
  Threaded:=True;
  AcceptIdleTimeout:=250;
  OnAcceptIdle:=@Ready;
  Active:=True;
end;

procedure UseAppFolder;
{$ifdef windows}
var Buf: array[0..32767] of WideChar; Folder: UnicodeString;
begin
  SetString(Folder,PWideChar(@Buf[0]),GetModuleFileNameW(0,@Buf[0],Length(Buf)));
  if not SetCurrentDirectoryW(PWideChar(ExtractFilePath(Folder))) then RaiseLastOSError;
end;
{$else}
begin
  SetCurrentDir(ExtractFilePath(ExpandFileName(ParamStr(0))));
end;
{$endif}

var Server: TDashboard;
begin
  SetMultiByteConversionCodePage(CP_UTF8);
  {$ifdef windows}SetConsoleOutputCP(65001);{$endif}
  try
    if ParamStr(1)='--test' then begin TestAll; Halt(0); end;
    UseAppFolder;
    if not FileExists('fuel.sqlite') then LoadExample;
    Server:=TDashboard.Create(nil);
    try
      Server.Run;
    finally
      Server.Free;
    end;
  except
    on E: Exception do
    begin
      WriteLn('FuelDesk: ',E.Message);
      WriteLn('Check files, folder permissions and port 18637. Press Enter.');
      ReadLn;
      Halt(1);
    end;
  end;
end.
