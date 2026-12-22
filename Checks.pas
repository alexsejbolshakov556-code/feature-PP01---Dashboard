unit Checks;
{$mode objfpc}{$H+}{$codepage utf8}
interface
procedure TestAll;
implementation
uses SysUtils, fpjson, Production;

var Passed: Integer;

procedure Check(Condition: Boolean; const Title: string);
begin
  if not Condition then raise Exception.Create('FAIL: '+Title);
  Inc(Passed);
  WriteLn('OK ', Passed, ' - ', Title);
end;

procedure Reject(const Line, Title: string);
var Data: TJSONArray; R: TEntry; Failed: Boolean;
begin
  Failed:=False;
  Data:=ReadCSV(Line);
  try
    try
      R:=CheckRow(Data.Arrays[0],2);
    except
      on E: EInput do Failed:=True;
    end;
    Check(Failed,Title);
  finally
    Data.Free;
  end;
end;

procedure TestAll;
var M,Data: TJSONArray; R: TEntry;
begin
  Passed:=0;
  M:=Metrics(2000,2000,40);
  try
    Check(M.Floats[2]=100,'plan 100%');
    Check(M.Floats[4]=2,'delayed 2%');
  finally
    M.Free;
  end;
  M:=Metrics(0,0,0);
  try
    Check((M[2].JSONType=jtNull) and (M[4].JSONType=jtNull),'zero denominator');
  finally
    M.Free;
  end;
  M:=Metrics(17700,18110,247);
  try
    Check(Abs(M.Floats[2]-102.32)<0.00001,'rounding');
  finally
    M.Free;
  end;
  Data:=ReadCSV('01.12.2026,1000,950,19');
  try
    R:=CheckRow(Data.Arrays[0],2);
    Check((R.Day='2026-12-01') and (R.Actual=950),'CSV and date');
  finally
    Data.Free;
  end;
  Reject('31.02.2026;100;90;1','invalid date');
  Reject('01.12.2026;100;90;91','too many delayed');
  Reject('01.12.2026;-1;90;1','negative plan');
  Reject('01.12.2026;100;90.5;1','fractional quantity');
  Reject('01.12.2026;100;90','missing column');
  WriteLn('PASSED: ',Passed);
end;
end.
