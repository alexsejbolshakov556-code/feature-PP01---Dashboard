unit Production;
{$mode objfpc}{$H+}{$codepage utf8}

interface
uses SysUtils, Classes, fpjson, jsonparser, sqlite3conn, sqldb;

type
  EInput = class(Exception);
  TEntry = record
    Day: string;
    Plan, Actual, Delayed: Int64;
  end;

function ReadCSV(const Text: string): TJSONArray;
function CheckRow(Row: TJSONArray; N: Integer): TEntry;
function Metrics(P, A, B: Int64): TJSONArray;
procedure ImportRows(Data: TJSONArray; const Title: string);
function GetReport(FirstDay, LastDay: string): TJSONObject;

implementation
const
  DBFile = 'fuel.sqlite';
  Columns: array[0..3] of string = ('Дата', 'План', 'Факт', 'Задержано');

// Сначала приводим российскую дату к виду ГГГГ-ММ-ДД.
// В таком виде SQLite может сравнивать даты как обычные строки.
function ISODate(const Text: string): string;
var S: string; Y,M,D: Integer; Temp: TDateTime;
begin
  S := Trim(Text);
  Result := '';
  if Length(S) <> 10 then Exit;
  if (S[3]='.') and (S[6]='.') then
    S := Copy(S,7,4)+'-'+Copy(S,4,2)+'-'+Copy(S,1,2);
  if (S[5]<>'-') or (S[8]<>'-') then Exit;
  Y := StrToIntDef(Copy(S,1,4),0);
  M := StrToIntDef(Copy(S,6,2),0);
  D := StrToIntDef(Copy(S,9,2),0);
  if (Y>0) and (M>0) and (D>0) and TryEncodeDate(Y,M,D,Temp) then
    if FormatDateTime('yyyy-mm-dd',Temp)=S then Result:=S;
end;

function ReadCSV(const Text: string): TJSONArray;
var Lines, Fields: TStringList; I,J: Integer; Row: TJSONArray; S: string;
begin
  Lines:=TStringList.Create;
  Fields:=TStringList.Create;
  Result:=TJSONArray.Create;
  try
    try
      Lines.Text:=Text;
      if Lines.Count=0 then raise EInput.Create('Файл пуст.');
      if Lines.Count>10001 then raise EInput.Create('Допустимо до 10 000 строк.');
      Fields.StrictDelimiter:=True;
      Fields.Delimiter:=';';
      if Pos(';',Lines[0])=0 then Fields.Delimiter:=',';
      for I:=0 to Lines.Count-1 do
      begin
        S:=Lines[I];
        if (I=0) and (Copy(S,1,3)=#$EF#$BB#$BF) then Delete(S,1,3);
        Fields.DelimitedText:=S;
        Row:=TJSONArray.Create;
        Result.Add(Row);
        for J:=0 to Fields.Count-1 do Row.Add(Trim(Fields[J]));
      end;
    except
      Result.Free;
      raise;
    end;
  finally
    Fields.Free;
    Lines.Free;
  end;
end;

function CheckRow(Row: TJSONArray; N: Integer): TEntry;
var Value: array[1..3] of Int64; I,J: Integer; S,Prefix: string;
begin
  Prefix:='Строка '+IntToStr(N)+': ';
  if Row.Count<>4 then raise EInput.Create(Prefix+'нужно четыре значения.');
  Result.Day:=ISODate(Row.Strings[0]);
  if Result.Day='' then raise EInput.Create(Prefix+'проверьте дату (ДД.ММ.ГГГГ).');
  for I:=1 to 3 do
  begin
    S:=Trim(Row.Strings[I]);
    if (Length(S)=0) or (Length(S)>9) then
      raise EInput.Create(Prefix+Columns[I]+' — нужно число от 0 до 999 999 999.');
    for J:=1 to Length(S) do
      if not (S[J] in ['0'..'9']) then
        raise EInput.Create(Prefix+Columns[I]+' — нужно целое неотрицательное число.');
    Value[I]:=StrToInt64(S);
  end;
  Result.Plan:=Value[1];
  Result.Actual:=Value[2];
  Result.Delayed:=Value[3];
  if Result.Delayed>Result.Actual then
    raise EInput.Create(Prefix+'объём с задержкой превышает фактическую отгрузку.');
end;

// Проценты по периоду считаем от сумм, а не как среднее дневных процентов.
function Metrics(P, A, B: Int64): TJSONArray;
  procedure AddPercent(Part,Total: Int64);
  begin
    if Total=0 then Result.Add(TJSONNull.Create)
    else Result.Add(((Part*10000 + Total div 2) div Total)/100);
  end;
begin
  Result:=TJSONArray.Create;
  Result.Add(P);
  Result.Add(A);
  AddPercent(A,P);
  Result.Add(B);
  AddPercent(B,A);
end;

function OpenDB: TSQLite3Connection;
begin
  Result:=TSQLite3Connection.Create(nil);
  try
    Result.DatabaseName:=DBFile;
    Result.Transaction:=TSQLTransaction.Create(Result);
    Result.Open;
    Result.Transaction.StartTransaction;
  except
    Result.Free;
    raise;
  end;
end;

procedure ImportRows(Data: TJSONArray; const Title: string);
var DB: TSQLite3Connection; Q: TSQLQuery; I,Count: Integer;
    Items: array of TEntry; R: TJSONArray;
begin
  if (Data.Count=0) or (Data[0].JSONType<>jtArray) then raise EInput.Create('Нет заголовка.');
  if Data.Count>10001 then raise EInput.Create('Допустимо до 10 000 строк.');
  R:=Data.Arrays[0];
  for I:=0 to 3 do
    if (R.Count<>4) or (Trim(R.Strings[I])<>Columns[I]) then
      raise EInput.Create('Нужны столбцы по порядку: Дата, План, Факт, Задержано.');
  SetLength(Items,Data.Count);
  Count:=0;
  for I:=1 to Data.Count-1 do
  begin
    R:=Data.Arrays[I];
    if R.Count=0 then Continue;
    Items[Count]:=CheckRow(R,I+1);
    Inc(Count);
  end;
  if Count=0 then raise EInput.Create('После заголовка нет данных.');

  // Все строки уже проверены. Изменяем обе таблицы одной транзакцией.
  DB:=OpenDB;
  try
    DB.ExecuteDirect('CREATE TABLE IF NOT EXISTS shipments(day TEXT, plan INTEGER, actual INTEGER, late INTEGER)');
    DB.ExecuteDirect('CREATE TABLE IF NOT EXISTS source(title TEXT)');
    DB.ExecuteDirect('DELETE FROM shipments');
    DB.ExecuteDirect('DELETE FROM source');
    Q:=TSQLQuery.Create(DB);
    Q.Database:=DB;
    Q.SQL.Text:='INSERT INTO source VALUES (:title)';
    Q.Params[0].AsString:=Title;
    Q.ExecSQL;
    Q.SQL.Text:='INSERT INTO shipments VALUES (:day,:plan,:actual,:late)';
    Q.Prepare;
    for I:=0 to Count-1 do
    begin
      Q.Params[0].AsString:=Items[I].Day;
      Q.Params[1].AsLargeInt:=Items[I].Plan;
      Q.Params[2].AsLargeInt:=Items[I].Actual;
      Q.Params[3].AsLargeInt:=Items[I].Delayed;
      Q.ExecSQL;
    end;
    DB.Transaction.Commit;
  finally
    DB.Free;
  end;
end;

function GetReport(FirstDay, LastDay: string): TJSONObject;
var DB: TSQLite3Connection; Q: TSQLQuery; Rows,Row: TJSONArray;
    P,A,B,SumP,SumA,SumB: Int64;
begin
  Result:=TJSONObject.Create;
  try
    DB:=OpenDB;
    try
      Q:=TSQLQuery.Create(DB);
      Q.Database:=DB;
      Q.SQL.Text:='SELECT title, min(day), max(day) FROM shipments,source';
      Q.Open;
      Result.Add('name',Q.Fields[0].AsString);
      if FirstDay='' then FirstDay:=Q.Fields[1].AsString;
      if LastDay='' then LastDay:=Q.Fields[2].AsString;
      Q.Close;
      if (ISODate(FirstDay)='') or (ISODate(LastDay)='') or (FirstDay>LastDay) then
        raise EInput.Create('Проверьте начало и конец периода.');
      Result.Add('start',FirstDay);
      Result.Add('end',LastDay);
      Q.SQL.Text:='SELECT day, CAST(SUM(plan) AS TEXT), CAST(SUM(actual) AS TEXT), CAST(SUM(late) AS TEXT) FROM shipments '+
        'WHERE day BETWEEN :first AND :last GROUP BY day ORDER BY day';
      Q.Params[0].AsString:=FirstDay;
      Q.Params[1].AsString:=LastDay;
      Q.Open;
      Rows:=TJSONArray.Create;
      Result.Add('rows',Rows);
      SumP:=0; SumA:=0; SumB:=0;
      while not Q.EOF do
      begin
        P:=StrToInt64(Q.Fields[1].AsString);
        A:=StrToInt64(Q.Fields[2].AsString);
        B:=StrToInt64(Q.Fields[3].AsString);
        Row:=TJSONArray.Create;
        Rows.Add(Row);
        Row.Add(Q.Fields[0].AsString);
        Row.Add(P); Row.Add(A); Row.Add(B);
        Inc(SumP,P); Inc(SumA,A); Inc(SumB,B);
        Q.Next;
      end;
      Result.Add('totals',Metrics(SumP,SumA,SumB));
      Q.Close;
      DB.Transaction.Commit;
    finally
      DB.Free;
    end;
  except
    Result.Free;
    raise;
  end;
end;
end.
