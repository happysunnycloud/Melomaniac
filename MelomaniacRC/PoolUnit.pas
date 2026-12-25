unit PoolUnit;

interface

uses
    System.Classes
  , System.Generics.Collections
  , FMX.Controls
  , FMX.Layouts
  , ControlPanelFrameUnit
  , Net.Client
  , Net.RequestHeaders
  , Net.Types
  , Net.Exceptions
  , CommonTypesUnit
  , TypesUnit
  , PlayListFrameUnit
  , FMX.Forms
  , ParamsExtUnit
  ;

type
  TMRC = class;
  TMRCList = TList<TMRC>;

  TGetPlayStateThread = class;

  TMRC = class
  strict private
    procedure RunRewind(const ARewindDirection: TRewindDirection);
  strict private
    FIdent: String;
    FListOwner: TMRCList;

    FHostName: String;
    FIP: String;
    FPort: Word;
    FPassword: String;
    FRCControlFrame: TControlPanelFrame;
    FPlayListFrame: TPlayListFrame;
    FNetClient: TNetClient;

    FRewindDirection: TRewindDirection;
    FIsRewindActivated: Boolean;

    FCurrentCompositionPath: String;

    function GetIndex: Integer;
    function CheckIsRewindActivated: Boolean;

    procedure SendRequest(
      const ARequestHeader: TRequestHeader); overload;
    procedure SendRequest(
      const ARequestHeader: TRequestHeader;
      const AParams: TParamsExt); overload;

    procedure DoConnectButtonClick(Sender: TObject);
    procedure DoPlayButtonClick(Sender: TObject);
    procedure DoVolumeUpButtonClick(Sender: TObject);
    procedure DoVolumeDownButtonClick(Sender: TObject);
    procedure DoNextButtonClick(Sender: TObject);
    procedure DoPrevButtonClick(Sender: TObject);
    procedure DoNextNSecsButtonClick(Sender: TObject);
    procedure DoPrevNSecsButtonClick(Sender: TObject);
    procedure DoCompositionNameTopLayoutClick(Sender: TObject);
    procedure DoPlayListFrameCloseButtonClick(Sender: TObject);
    procedure DoPlayListItemClick(Sender: TObject);
    procedure DoVolumePanelClick(Sender: TObject);

    procedure DoClientConnect;
    procedure DoClientAuthorized(const ACredential: TCredential);
    procedure DoClientDisconnect;
    procedure DoClientRead;
    procedure DoClientException(const AExceptionCode: TNetExceptionCode);

    procedure ConnectButtonHandlers;
    procedure DisconnectButtonHandlers;
  strict private
    FGetPlayStateThread: TGetPlayStateThread;

    procedure StartRequestPlayState(const ANetClient: TNetClient);
    procedure StopRequestPlayState;
  public
    constructor Create(
      const AListOwner: TMRCList;
      const AHostName: String;
      const AIP: String;
      const APort: Word;
      const APassword: String);
    destructor Destroy; override;

    procedure HighlightCurrentComposition;
    procedure SetRewindDirection(const ARewindDirection: TRewindDirection);

    property Ident: String read FIdent;
    property ListOwner: TMRCList read FListOwner;
    property HostName: String read FHostName write FHostName;
    property IP: String read FIP write FIP;
    property Port: Word read FPort write FPort;
    property Password: String read FPassword write FPassword;

    property RCControlFrame: TControlPanelFrame
      read FRCControlFrame write FRCControlFrame;
    property PlayListFrame: TPlayListFrame
      read FPlayListFrame write FPlayListFrame;
    property NetClient: TNetClient read FNetClient;

    property _Index: Integer read GetIndex;

    property CurrentCompositonPath: String
      read FCurrentCompositionPath write FCurrentCompositionPath;
  public
    procedure Disconnect;
  end;

  TMRCPool = class
  strict private
    FRCList: TMRCList;
    procedure LoadPool;
    procedure Clear;
  public
    constructor Create;
    destructor Destroy; override;

    function AddRC(
      const AHostName: String;
      const AIP: String;
      const APort: Word;
      const APassword: String): TMRC;
    procedure FreeRC(var ARC: TMRC);

    procedure Refresh;
    function TryGetRC(const ARCIdent: String; var ARC: TMRC): Boolean;
    function IsHostNameExists(const AHostName: String): Boolean;
    function IsIPExists(const AIP: String): Boolean;

    procedure EnumerateRCHosts(const AHostCallbackProc: THostCallbackProc);
  end;

  TGetPlayStateThread = class(TThread)
  strict private
    FNetClient: TNetClient;
  protected
    procedure Execute; override;
  public
    constructor Create(const ANetClient: TNetClient);
  end;

implementation

uses
    System.SysUtils
  , Xml.XMLIntf
  , ToolsUnit
  , FMX.Types
  , StringToolsUnit
  , RCFunctionManagerUnit
  , ConstantsUnit
  , CryptoUtils
//  , FMX.ControlToolsUnit
  , AppManagerUnit
  , PlayListItemFrameUnit
  ;

{ TMRC }

constructor TMRC.Create(
  const AListOwner: TMRCList;
  const AHostName: String;
  const AIP: String;
  const APort: Word;
  const APassword: String);
begin
  if not Assigned(AListOwner) then
    raise Exception.Create('List owner is nil');

  FIdent := TStringTools.GenIdent('RCIdent', '::');

  FListOwner := AListOwner;
  FHostName := AHostName;
  FIP := AIP;
  FPort := APort;
  FPassword := APassword;

  FRewindDirection := rdNone;
  FIsRewindActivated := false;

  FCurrentCompositionPath := '';

  FGetPlayStateThread := nil;

  FRCControlFrame := TTools.BuildRCControl(AppManager.RCScrollBox, FIdent);
  FRCControlFrame.HostNameLabel.Text := FHostName;

  FPlayListFrame := nil;

  // Здесь назначаем обработку только для кнопки подключения
  FRCControlFrame.ConnectButton.OnClick := DoConnectButtonClick;
  // Остальные сбработчики назначаем через ConnectButtonHandlers
  // В событии DoClientConnect
  // Снимаем обработчики через DisconnectButtonHandlers
  // В событии DoClientAuthorized

  FNetClient := TNetClient.Create(FHostName, FIP, FPort);
  FNetClient.OnConnected := DoClientConnect;
  FNetClient.OnAuthorized := DoClientAuthorized;
  FNetClient.OnDisconnected := DoClientDisconnect;
  FNetClient.OnRead := DoClientRead;
  FNetClient.OnException := DoClientException;
end;

destructor TMRC.Destroy;
begin
  // Просто нилим, его удалит владелец
  FRCControlFrame := nil;
  // Просто нилим, его удалит владелец
  FPlayListFrame := nil;

  StopRequestPlayState;
  FreeAndNil(FNetClient);
  FreeAndNil(FPlayListFrame);

  inherited;
end;

procedure TMRC.RunRewind(const ARewindDirection: TRewindDirection);
begin
  case ARewindDirection of
    rdForward:
    begin
      SendRequest(TRequestHeader.rqNextNSecs);
      Self.FRCControlFrame.NextNSecsButton.Text := FORWARD_REWIND_ON;
    end;
    rdBackward:
    begin
      SendRequest(TRequestHeader.rqPrevNSecs);
      Self.FRCControlFrame.PrevNSecsButton.Text := BACKWARD_REWIND_ON;
    end;
    rdNone:
    begin
      Exit;
    end;
  end;
  // Здесь выставляем жестко, не ориентируясь на синхронизацию с сервером
  FRewindDirection := ARewindDirection;
end;

function TMRC.GetIndex: Integer;
begin
  Result := ListOwner.IndexOf(Self);

  if Result < 0 then
    raise Exception.Create('RC instance not found in list');
end;

function TMRC.CheckIsRewindActivated: Boolean;
begin
  Self.FRCControlFrame.NextNSecsButton.Text := FORWARD_REWIND_OFF;
  Self.FRCControlFrame.PrevNSecsButton.Text := BACKWARD_REWIND_OFF;

  Result := FRewindDirection <> rdNone;

  if Result then
  begin
    SendRequest(TRequestHeader.rqStopRewind);

    FRewindDirection := TRewindDirection.rdNone;
  end;
end;

procedure TMRC.SendRequest(const ARequestHeader: TRequestHeader);
begin
  if not FNetClient.IsConnected then
    Exit;

  TRCFunctionManager.SendRequest(FNetClient, ARequestHeader.Code);
end;

procedure TMRC.SendRequest(
  const ARequestHeader: TRequestHeader;
  const AParams: TParamsExt);
begin
  if not FNetClient.IsConnected then
    Exit;

  TRCFunctionManager.SendRequest(
    FNetClient, ARequestHeader.Code,
    AParams);
end;

procedure TMRC.DoConnectButtonClick(Sender: TObject);
begin
  if not FNetClient.IsConnected then
  begin
    FNetClient.Login :=
      TCryptoUtils.EncryptString('Melomaniac', TTools.GetCryptoKey);
    FNetClient.Password := FPassword;
    FNetClient.IP := FIP;
    FNetClient.Port := FPort;
    FNetClient.Connect;
    TRCFunctionManager.Connect(Self);
  end
  else
    FNetClient.Disconnect;
end;

procedure TMRC.DoPlayButtonClick(Sender: TObject);
begin
  CheckIsRewindActivated;

  SendRequest(TRequestHeader.rqPlay);
end;

procedure TMRC.DoVolumeUpButtonClick(Sender: TObject);
begin
  SendRequest(TRequestHeader.rqVolumeUp);
end;

procedure TMRC.DoVolumeDownButtonClick(Sender: TObject);
begin
  SendRequest(TRequestHeader.rqVolumeDown);
end;

procedure TMRC.DoNextButtonClick(Sender: TObject);
begin
  CheckIsRewindActivated;

  SendRequest(TRequestHeader.rqNext);
end;

procedure TMRC.DoPrevButtonClick(Sender: TObject);
begin
  CheckIsRewindActivated;

  SendRequest(TRequestHeader.rqPrev);
end;

procedure TMRC.DoNextNSecsButtonClick(Sender: TObject);
var
  RewindDirection: TRewindDirection;
begin
  RewindDirection := FRewindDirection;

  if not CheckIsRewindActivated then
  begin
    RunRewind(rdForward);
  end
  else
  begin
    if RewindDirection = TRewindDirection.rdBackward then
    begin
      RunRewind(rdForward);
    end;
  end;
end;

procedure TMRC.DoPrevNSecsButtonClick(Sender: TObject);
var
  RewindDirection: TRewindDirection;
begin
  RewindDirection := FRewindDirection;

  if not CheckIsRewindActivated then
  begin
    RunRewind(rdBackward);
  end
  else
  begin
    if RewindDirection = TRewindDirection.rdForward then
    begin
      RunRewind(rdBackward);
    end;
  end;
end;

procedure TMRC.DoCompositionNameTopLayoutClick(Sender: TObject);
begin
  FPlayListFrame := TPlayListFrame.Create(AppManager.MainContentLayout);
  FPlayListFrame.Parent := AppManager.MainContentLayout;
  FPlayListFrame.Align := TAlignLayout.Contents;
  FPlayListFrame.CloseButton.OnClick := DoPlayListFrameCloseButtonClick;
  FPlayListFrame.OnPlayListItemClick := DoPlayListItemClick;

  SendRequest(TRequestHeader.rqGetPlayList);
end;

procedure TMRC.DoVolumePanelClick(Sender: TObject);
begin
  SendRequest(TRequestHeader.rqMuteUnMute);
end;

procedure TMRC.DoPlayListFrameCloseButtonClick(Sender: TObject);
begin
  FreeAndNil(FPlayListFrame);
end;

procedure TMRC.DoPlayListItemClick(Sender: TObject);
var
  PlayListItemFrame: TPlayListItemFrame;
  Path: String;
  Params: TParamsExt;
begin
  if not (Sender is TPlayListItemFrame) then
    raise Exception.Create('Sender is not a ' + TPlayListItemFrame.ClassName);

  PlayListItemFrame := TPlayListItemFrame(Sender);
  Path := PlayListItemFrame.CompositionPath;

  Params := TParamsExt.Create;
  try
    Params.AddAsType(Path, varUString, 'Path');
    SendRequest(rqSetCurrentComposition, Params);
  finally
    FreeAndNil(Params);
  end;
end;

procedure TMRC.DoClientConnect;
begin
  FIsRewindActivated := false;
  FRewindDirection := rdNone;
end;

procedure TMRC.DoClientAuthorized(const ACredential: TCredential);
begin
  TRCFunctionManager.ClientConnected(Self);
  StartRequestPlayState(FNetClient);

  ConnectButtonHandlers;
end;

procedure TMRC.DoClientDisconnect;
begin
  StopRequestPlayState;
  TRCFunctionManager.ClientDisconnected(Self);

  DisconnectButtonHandlers;
end;

procedure TMRC.DoClientRead;
begin
  TRCFunctionManager.ClientRead(Self);
end;

procedure TMRC.DoClientException(const AExceptionCode: TNetExceptionCode);
begin
  TRCFunctionManager.ClientException(Self);
end;

procedure TMRC.Disconnect;
begin
  DoClientDisconnect;
end;

procedure TMRC.ConnectButtonHandlers;
begin
  FRCControlFrame.PlayButton.OnClick := DoPlayButtonClick;
  FRCControlFrame.VolumeUpButton.OnClick := DoVolumeUpButtonClick;
  FRCControlFrame.VolumeDownButton.OnClick := DoVolumeDownButtonClick;
  FRCControlFrame.NextButton.OnClick := DoNextButtonClick;
  FRCControlFrame.PrevButton.OnClick := DoPrevButtonClick;
  FRCControlFrame.NextNSecsButton.OnClick := DoNextNSecsButtonClick;
  FRCControlFrame.PrevNSecsButton.OnClick := DoPrevNSecsButtonClick;
  FRCControlFrame.CompotitionNameTopLayout.HitTest := true;
  FRCControlFrame.CompotitionNameTopLayout.OnClick :=
    DoCompositionNameTopLayoutClick;
  FRCControlFrame.VolumePanel.OnClick := DoVolumePanelClick;
end;

procedure TMRC.DisconnectButtonHandlers;
begin
  FRCControlFrame.PlayButton.OnClick := nil;
  FRCControlFrame.VolumeUpButton.OnClick := nil;
  FRCControlFrame.VolumeDownButton.OnClick := nil;
  FRCControlFrame.NextButton.OnClick := nil;
  FRCControlFrame.PrevButton.OnClick := nil;
  FRCControlFrame.NextNSecsButton.OnClick := nil;
  FRCControlFrame.PrevNSecsButton.OnClick := nil;

  FRCControlFrame.NextNSecsButton.Text := FORWARD_REWIND_OFF;
  FRCControlFrame.PrevNSecsButton.Text := BACKWARD_REWIND_OFF;
end;

procedure TMRC.HighlightCurrentComposition;
begin
  if Assigned(FPlayListFrame) then
    if not FCurrentCompositionPath.IsEmpty then
      FPlayListFrame.HighlightComposition(FCurrentCompositionPath);
end;

procedure TMRC.SetRewindDirection(const ARewindDirection: TRewindDirection);
begin
  FRewindDirection := ARewindDirection;

  case FRewindDirection of
    rdNone:
      begin
        RCControlFrame.NextNSecsButton.Text := FORWARD_REWIND_OFF;
        RCControlFrame.PrevNSecsButton.Text := BACKWARD_REWIND_OFF;
      end;
    rdForward:
      RCControlFrame.NextNSecsButton.Text := FORWARD_REWIND_ON;
    rdBackward:
      RCControlFrame.PrevNSecsButton.Text := BACKWARD_REWIND_ON;
  end;
end;

procedure TMRC.StartRequestPlayState(
  const ANetClient: TNetClient);
begin
  FGetPlayStateThread := TGetPlayStateThread.Create(ANetClient);
end;

procedure TMRC.StopRequestPlayState;
begin
  if not Assigned(FGetPlayStateThread) then
    Exit;

  FGetPlayStateThread.Terminate;
  FGetPlayStateThread.WaitFor;
  FreeAndNil(FGetPlayStateThread);
end;

{ TMRCPool }

constructor TMRCPool.Create;
begin
  FRCList := TMRCList.Create;

  TThread.ForceQueue(nil,
    procedure
    begin
      LoadPool;
    end);
end;

destructor TMRCPool.Destroy;
begin
  Clear;

  FreeAndNil(FRCList);

  inherited;
end;

function TMRCPool.AddRC(
  const AHostName: String;
  const AIP: String;
  const APort: Word;
  const APassword: String): TMRC;
var
  RC: TMRC;
begin
  RC := TMRC.Create(
    FRCList, AHostName, AIP, APort, APassword);

  FRCList.Add(RC);

  Result := RC;
end;

procedure TMRCPool.FreeRC(var ARC: TMRC);
var
  ScrollBox: TScrollBox;
begin
  ScrollBox := AppManager.RCScrollBox;
  ScrollBox.BeginUpdate;
  try
    ScrollBox.Content.RemoveObject(ARC.RCControlFrame);
  finally
    ScrollBox.EndUpdate;
  end;

  FRCList.Remove(ARC);
  FreeAndNil(ARC);
end;

procedure TMRCPool.LoadPool;
var
  i:                      Word;
  HostName:               String;
  IP:                     String;
  Port:                   Word;
  Password:               String;
  RC:                     TMRC;
  ScrollBox: TScrollBox;
begin
  ScrollBox := AppManager.RCScrollBox;
  ScrollBox.BeginUpdate;
  try
    RC := nil;
    i := 0;
    TTools.LoadHosts(
      procedure (
        const AHostName: String;
        const AIP: String;
        const APort: Word;
        const APassword: String)
      begin
        HostName := AHostName;
        IP := AIP;
        Port := Word(APort);
        Password := APassword;

        RC := AddRC(HostName, IP, Port, Password);

        if i > 0 then
        begin
          RC.RCControlFrame.TopSplitterRectangle.Height := 0;
        end;

        Inc(i);
      end);

    if Assigned(RC) then
    begin
      ScrollBox.Height := 0;
      if Assigned(RC) then
        ScrollBox.Height := RC.RCControlFrame.Height * i;
    end;
  finally
    ScrollBox.EndUpdate;
  end;
end;

procedure TMRCPool.Clear;
var
  Obj: TFmxObject;
  ScrollBox: TScrollBox;
begin
  ScrollBox := AppManager.RCScrollBox;
  ScrollBox.BeginUpdate;
  try
    while FRCList.Count > 0 do
    begin
      Obj := FRCList[0].RCControlFrame;
      // Важно вначале удалить RC,
      // здесь останаваливается поток обработки входящих сообщений
      // Потом уже удалить его контролы
      FRCList[0].Free;
      FRCList.Delete(0);
      ScrollBox.RemoveObject(Obj);
      Obj.Free;
      //asd debug
    end;
  finally
    ScrollBox.EndUpdate;
  end;
end;

procedure TMRCPool.Refresh;
begin
  Clear;

  LoadPool;
end;

function TMRCPool.TryGetRC(const ARCIdent: String; var ARC: TMRC): Boolean;
var
  RC: TMRC;
begin
  Result := false;
  ARC := nil;

  for RC in FRCList do
  begin
    if RC.Ident = ARCIdent then
    begin
      ARC := RC;

      Exit(true);
    end;
  end;
end;

function TMRCPool.IsHostNameExists(const AHostName: String): Boolean;
var
  RC: TMRC;
begin
  Result := false;

  for RC in FRCList do
  begin
    if RC.HostName = AHostName then
      Exit(true);
  end;
end;

function TMRCPool.IsIPExists(const AIP: String): Boolean;
var
  RC: TMRC;
begin
  Result := false;

  for RC in FRCList do
  begin
    if RC.IP = AIP then
      Exit(true);
  end;
end;

procedure TMRCPool.EnumerateRCHosts(
  const AHostCallbackProc: THostCallbackProc);
var
  RC: TMRC;
begin

  for RC in FRCList do
  begin
    AHostCallbackProc(
      RC.HostName,
      RC.IP,
      RC.Port,
      RC.Password);
  end;
end;

{ TGetPlayStateThread }

constructor TGetPlayStateThread.Create(const ANetClient: TNetClient);
begin
  if not Assigned(ANetClient) then
    raise Exception.Create('ANetClient is nil');

  FNetClient := ANetClient;

  inherited Create(false);
end;

procedure TGetPlayStateThread.Execute;
var
  TimeOut: Integer;
  Count: Integer;
begin
  TimeOut := REQUEST_PLAY_STATE_TIME_INTERVAL div 100;
  while not Terminated do
  begin
    TRCFunctionManager.SendRequest(
      FNetClient,
      TRequestHeader.rqCurrentPlayState.Code);

    Count := 0;
    while (not Terminated) and (Count < Timeout) do
    begin
      Sleep(100);

      Inc(Count);
    end;
  end;
end;

end.
