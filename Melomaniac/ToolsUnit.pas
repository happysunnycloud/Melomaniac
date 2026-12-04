unit ToolsUnit;

interface

uses
    System.UITypes
  , System.Generics.Collections
  , System.Classes
  , System.SysUtils
  , FMX.Controls
  , FMX.Media
  , StateUnit
  , MelomaniacUnit
  , DBAccessUnit
  , PlayListUnit
  , CommonTypesUnit
  , FMX.MessageBox
  ;

type
  TTools = class
  strict private
    class var FDBAccess: TDBAccess;
    class var FCurrentRenderPlayState: TPlayState;
    class var FHookedOnMouseEnterHandlerDict: TDictionary<TControl, TControl>;
    class var FHookedOnMouseLeaveHandlerDict: TDictionary<TControl, TControl>;

    class var FPleaseWaitMessageBoxRef: TMessageBoxForm;

    class procedure SetLeafePath(
      const AControl: TControl;
      const ADestPath: String);
    class function GetLeafePath(
      const AControl: TControl): String;

    class function PathIndexByLeafControl(const AControl: TControl): Integer;

    class procedure HookedOnMouseEnterHandler(Sender: TObject);
    class procedure HookedOnMouseLeaveHandler(Sender: TObject);

    class procedure DoClosePleaseWaitMessageBox(
      Sender: TObject; var Action: TCloseAction);
  public
    class procedure Init;
    class procedure UnInit;

    class procedure RenderPlayState(const APlayState: TPlayState);
    class procedure RenderTimelineCaretPosition(const AX: Single);
    class procedure RenderVolumeCaretPosition(const AX: Single);
    class function ReadMousePosition(const AControl: TControl): Single;
    class function TimelineMousePositionToTime(const AX: Single): TMediaTime;
    class function TimeToXPosition(const ATime: TMediaTime): Single;
    class function VolumeMousePositionToVolume(const AX: Single): Single;
    class function VolumeToXPosition(const AVolume: Single): Single;
    class procedure DisplayCurrentComposition;
    class procedure ConnectGlowEffect(
      const AExceptControls: array of TControl);
    class procedure ConnectHeighlightGlowEffect(
      const AExceptControls: array of TControl;
      const AColor: TAlphaColor;
      const AName: String);
    class procedure ChooseDestinationPath(const AControl: TControl);
    class function ChooseMainFolder: String;

    class procedure DisplayLeafPath(const AControl: TControl; const APath: String);
    class function LeafeControlByPathIndex(const APathIndex: Integer): TControl;
    class function LeafeToControl(const ALeafe: TLeafe): TControl;
    class function ControlToLeafe(const AControl: TControl): TLeafe;
    class function SetOfPathsIndexToControl(const ASetOfPathsIndex: Integer): TControl;
    class function ControlToSetOfPathsIndex(const AControl: TControl): Integer;
    class procedure SetLeafeEmptyPath(const AControl: TControl);
    class procedure FillPaths(const ASetOfPathIndex: Integer);
    class procedure GlowEffectActivated(
      const AGlowEffectName: String;
      const AControl: TControl;
      const AActivated: Boolean);
    class procedure CreateHeighlightFailThread(const AControl: TControl);
    class function CopyComposition(
      const APathFrom: String; const APathTo: String): Boolean;
    class function MoveComposition(
      const APathFrom: String; const APathTo: String): Boolean;

    class function IsMouseOverControl(
      const AControl: TControl): Boolean;

//    class function CheckPath(const APath: String): Boolean;
    class procedure InsertPlayItemsListToDB(
      const APlayItemsList: TPlayItemsList);
    class procedure DeletePlayItemsListFromDB(
      const APlayItemsList: TPlayItemsList);
    class procedure SelectPlayItemsListFromDB(
      const AMainPath: String;
      const APlayItemsList: TPlayItemsList;
      const ADuplicateMode: Boolean);
    class function LeafePath(const AControl: TControl): String;

    class procedure OnMouseEnterHook(
      const ASourceControl: TControl;
      const ADestControl: TControl);
    class procedure OnMouseLeaveHook(
      const ASourceControl: TControl;
      const ADestControl: TControl);
    class procedure OnMouseDownkHook(
      const ASourceControl: TControl;
      const ADestControl: TControl);

    class function PasswordToCryptHash(const APassword: String): String;
    class function SetRCPort(const ARCPort: String): String;
    class function CheckRCLogin(const ALogin: String): Boolean;
    class function CheckRCPassword(const APassword: String): Boolean;
    class function GetCryptoKey: String;

    class function ShowPleaseWaitMessageBox: TMessageBoxForm;
    class procedure HidePleaseWaitMessageBox;
    class procedure ChangeMessageForPleaseWaitMessageBox(const AMessage: String);

    class procedure MoveToTrash(const AFileName: String);
  private
    class procedure OffHeighlight(const AControlsArray: array of TControl);
  public
    class procedure HeighlightChangeView(const AOn: Boolean);
    class procedure HeighlightCopyMode;
    class procedure HeighlightMarkMode;
    class procedure HeighlightLeafe;
    class procedure HeighlightDuplicateMode;
    class procedure HeighlightFail(const AControl: TControl);
    class procedure HeighlightSetOfPaths;
  end;

implementation

uses
    System.Types
  , System.IOUtils
  , Winapi.Windows
  , FMX.StdCtrls
  , FMX.Effects
  , FMX.Dialogs
  , FMX.Graphics
  , FMX.Objects
  , PlayControllerUnit
  , ConstantsUnit
  , FMX.ControlToolsUnit
  , FileToolsUnit
  , ThreadFactoryUnit
  , SQLTemplatesUnit
  , PlayListFormUnit
  , FMX.SingleSoundUnit
  , CryptoUtils
  , CommonConstantsUnit
  , CommonToolsUnit
  , HeighlightFailThreadUnit
  ;

{ TTools }

class procedure TTools.Init;

  procedure _CheckAndCreateDb(const ADBFileName: String);
  var
    DBFileName: String;
    DBFile: TFileStream;
  begin
    DBFileName := ADBFileName;
    if not FileExists(DBFileName) then
    begin
      try
        try
          DBFile := TFileStream.Create(DBFileName, fmCreate);
        except
          raise;
        end;
      finally
        FreeAndNil(DBFile);
      end;
    end;
  end;

var
  DBFileName: String;
begin
  FHookedOnMouseEnterHandlerDict := TDictionary<TControl, TControl>.Create;
  FHookedOnMouseLeaveHandlerDict := TDictionary<TControl, TControl>.Create;

  FCurrentRenderPlayState := psStop;

  DBFileName := 'Catalog.db';
  try
    _CheckAndCreateDb(DBFileName);
  except
    on e: Exception do
      raise Exception.CreateFmt('Fatal error: Can`t create "%s"', [DBFileName]);
  end;

  FDBAccess :=
    TDBAccess.Create(DBFileName, SQL_TEMPLATES_PATH, TTemplatesKind.tkPath);
  FDBAccess.CreateCatalogTable;

  FPleaseWaitMessageBoxRef := nil;
end;

class procedure TTools.UnInit;
begin
  FreeAndNil(FHookedOnMouseEnterHandlerDict);
  FreeAndNil(FHookedOnMouseLeaveHandlerDict);
  FreeAndNil(FDBAccess);
end;

class procedure TTools.RenderPlayState(const APlayState: TPlayState);
var
  MoveStep: Integer;
begin
  if FCurrentRenderPlayState = APlayState then
    Exit;

  FCurrentRenderPlayState := APlayState;

  MoveStep := MOVE_CONTROLS_STEP;

  case FCurrentRenderPlayState of
    psPlay: MoveStep := MoveStep;
    psPause,
    psStop: MoveStep := MoveStep * -1;
  end;

  MainForm.PrevTrackControl.Position.X :=
    MainForm.PrevTrackControl.Position.X - MoveStep * 2;
  MainForm.PrevNSecondsControl.Position.X :=
    MainForm.PrevNSecondsControl.Position.X - MoveStep;

  MainForm.NextTrackControl.Position.X :=
    MainForm.NextTrackControl.Position.X + MoveStep * 2;
  MainForm.NextNSecondsControl.Position.X :=
    MainForm.NextNSecondsControl.Position.X + MoveStep;

  MainForm.TopLeftControl.Position.X :=
    MainForm.TopLeftControl.Position.X - MoveStep;
  MainForm.TopLeftControl.Position.Y :=
    MainForm.TopLeftControl.Position.Y - MoveStep;

  MainForm.TopRightControl.Position.X    :=
    MainForm.TopRightControl.Position.X + MoveStep;
  MainForm.TopRightControl.Position.Y    :=
    MainForm.TopRightControl.Position.Y - MoveStep;

  MainForm.BottomLeftControl.Position.X  :=
    MainForm.BottomLeftControl.Position.X  - MoveStep;
  MainForm.BottomLeftControl.Position.Y  :=
    MainForm.BottomLeftControl.Position.Y  + MoveStep;

  MainForm.BottomRightControl.Position.X :=
    MainForm.BottomRightControl.Position.X + MoveStep;
  MainForm.BottomRightControl.Position.Y :=
    MainForm.BottomRightControl.Position.Y + MoveStep;

  MainForm.TopControlsLayout.Position.Y :=
    MainForm.TopControlsLayout.Position.Y - MoveStep;
  MainForm.BottomControlsLayout.Position.Y :=
    MainForm.BottomControlsLayout.Position.Y + MoveStep;
end;

class procedure TTools.RenderTimelineCaretPosition(const AX: Single);
var
  X: Single;
  HalfTimeLineControlWidth: Single;
  CurrentTime: Int64;
begin
  HalfTimeLineControlWidth := MainForm.TimelineCaretControl.Width / 2;
  X := AX;
  if (X >= 0) and (X <= MainForm.TimeLineControl.Width) then
  begin
    MainForm.TimelineCaretControl.Position.X := X - HalfTimeLineControlWidth;

    CurrentTime := TTools.TimelineMousePositionToTime(X);

    MainForm.CurrentTimeLabel.Text :=
      TSingleSound.GetHumanTime(CurrentTime)
  end;
end;

class procedure TTools.RenderVolumeCaretPosition(const AX: Single);
var
  X: Single;
  HalfVolumeCaretControlWidth: Single;
begin
  HalfVolumeCaretControlWidth := MainForm.VolumeCaretControl.Width / 2;
  X := AX;
  MainForm.VolumeCaretControl.Position.X := X - HalfVolumeCaretControlWidth;
end;

class function TTools.ReadMousePosition(const AControl: TControl): Single;
var
  ScreenPoint: TPoint;
  FormPoint: TPointF;
  ClientPoint: TPointF;
  PointF: TPointF;
  X: Single;
begin
  GetCursorPos(ScreenPoint);
  PointF := TPointF.Create(ScreenPoint);
  FormPoint := MainForm.ScreenToClient(PointF);
  ClientPoint := AControl.AbsoluteToLocal(FormPoint);

  X := ClientPoint.X;
  if X < 0 then
    Result := 0
  else
  if X > AControl.Width then
    Result := AControl.Width
  else
    Result := X;
end;

class function TTools.TimelineMousePositionToTime(const AX: Single): TMediaTime;
var
  X: Single;
  TimelineControl: TControl;
begin
  Result := 0;

  X := AX;
  TimelineControl := MainForm.TimelineControl;
  if (X < 0) or (X > TimelineControl.Width) then
    Exit;

  Result :=
    Round((TPlayController.Duration / TimelineControl.Width) * X);
end;

class function TTools.TimeToXPosition(const ATime: TMediaTime): Single;
var
  X: Single;
begin
  Result := 0;
  if TPlayController.Duration = 0 then
    Exit;

  X := ATime * (MainForm.TimelineControl.Width / TPlayController.Duration);
  Result := X;
end;

class function TTools.VolumeMousePositionToVolume(const AX: Single): Single;
var
  X: Single;
  VolumeControl: TControl;
begin
  Result := 0;

  X := AX;
  VolumeControl := MainForm.VolumeControl;
  if (X < 0) or (X > VolumeControl.Width) then
    Exit;

  Result := ((1 / VolumeControl.Width) * X);
end;

class function TTools.VolumeToXPosition(const AVolume: Single): Single;
var
  X: Single;
begin
//  X := (AVolume * MainForm.VolumeControl.Width) -
//    (MainForm.VolumeCaretControl.Width / 2);
  X := AVolume * (MainForm.VolumeControl.Width / 1);
  Result := X;
end;

class procedure TTools.DisplayCurrentComposition;
var
  Title: String;
  Path: String;
  Duration: String;
begin
  TPlayController.GetCurrentCompositonInfo(Title, Path, Duration);
  MainForm.InfoPanelTitleLabel.Text := Title;
  MainForm.InfoPanelTitleLabel.Hint := MainForm.InfoPanelTitleLabel.Text;
  MainForm.InfoPanelPathLabel.Text := Path;
  MainForm.InfoPanelPathLabel.Hint := MainForm.InfoPanelPathLabel.Text;
  MainForm.DurationLabel.Text := Duration;

  MainForm.TrayIcon.Hint := ExtractFileName(Path);
end;

class procedure TTools.ConnectGlowEffect(
  const AExceptControls: array of TControl);
var
  ExceptControls: array of TControl;
  i: Integer;
begin
  SetLength(ExceptControls, Length(AExceptControls));
  for i := 0 to Pred(Length(AExceptControls)) do
    ExceptControls[i] := AExceptControls[i];

  TControlTools.ControlEnumerator(MainForm,
    procedure (const AControl: TControl)

      function _IsExceptedControl(const AControl: TControl): Boolean;
      var
        i: Integer;
      begin
        Result := false;
        for i := 0 to Pred(Length(ExceptControls)) do
        begin
          if ExceptControls[i] = AControl then
            Exit(true);
        end;
      end;

    var
      GlowEffect: TInnerGlowEffect;
    begin
      if _IsExceptedControl(AControl) then
        Exit;

      GlowEffect := TInnerGlowEffect.Create(AControl);
      GlowEffect.Parent := AControl;
      GlowEffect.Opacity := 1;
      GlowEffect.Softness := 1;
      GlowEffect.Enabled := false;
      GlowEffect.Trigger := 'IsMouseOver=true';
      GlowEffect.Name := GLOW_EFFECT_IDENT;
    end
  );
end;

class procedure TTools.ConnectHeighlightGlowEffect(
  const AExceptControls: array of TControl;
  const AColor: TAlphaColor;
  const AName: String);
var
  ExceptControls: array of TControl;
  i: Integer;
begin
  SetLength(ExceptControls, Length(AExceptControls));
  for i := 0 to Pred(Length(AExceptControls)) do
    ExceptControls[i] := AExceptControls[i];

  TControlTools.ControlEnumerator(MainForm,
    procedure (const AControl: TControl)

      function _IsExceptedControl(const AControl: TControl): Boolean;
      var
        i: Integer;
      begin
        Result := false;
        for i := 0 to Pred(Length(ExceptControls)) do
        begin
          if ExceptControls[i] = AControl then
            Exit(true);
        end;
      end;

    var
      GlowEffect: TInnerGlowEffect;
    begin
      if _IsExceptedControl(AControl) then
        Exit;

      GlowEffect := TInnerGlowEffect.Create(AControl);
      GlowEffect.Parent := AControl;
      GlowEffect.Opacity := 1;
      GlowEffect.Softness := 0.5;
      GlowEffect.Enabled := false;
      GlowEffect.GlowColor := AColor;
      GlowEffect.Name := AName;
    end
  );
end;

class procedure TTools.DisplayLeafPath(
  const AControl: TControl;
  const APath: String);
var
  Component: TComponent;
  LeafeControlLabel: TLabel;
begin
  Component :=
    TControlTools.FindControl(AControl, Concat(AControl.Name, 'Label'));
  if not Assigned(Component) then
     raise Exception.
      Create('TTools.SetDestinationPath -> LeafeControlLabel is nil');

  LeafeControlLabel := Component as TLabel;
  LeafeControlLabel.Text := APath;
  LeafeControlLabel.Hint := LeafeControlLabel.Text;
end;

class function TTools.LeafeControlByPathIndex(const APathIndex: Integer): TControl;
begin
  Result := nil;

  if APathIndex = 0 then
    Result := MainForm.TopLeftControl
  else
  if APathIndex = 1 then
    Result := MainForm.TopRightControl
  else
  if APathIndex = 2 then
    Result := MainForm.BottomLeftControl
  else
  if APathIndex = 3 then
    Result := MainForm.BottomRightControl;
end;

class function TTools.PathIndexByLeafControl(const AControl: TControl): Integer;
begin
  Result := -1;
  if AControl = MainForm.TopLeftControl then
    Result := 0
  else
  if AControl = MainForm.TopRightControl then
    Result := 1
  else
  if AControl = MainForm.BottomLeftControl then
    Result := 2
  else
  if AControl = MainForm.BottomRightControl then
    Result := 3;

  if Result = -1 then
    raise Exception.
      CreateFmt('TTools.PathIndexByLeafeControl -> AControl "%s" not found',
        [AControl.Name]);
end;

class procedure TTools.HookedOnMouseEnterHandler(Sender: TObject);
var
  SourceControl: TControl;
  DestControl: TControl;
begin
  SourceControl := Sender as TControl;

  FHookedOnMouseEnterHandlerDict.TryGetValue(SourceControl, DestControl);

  if Assigned(DestControl) then
    TTools.GlowEffectActivated(
      GLOW_EFFECT_IDENT,
      DestControl,
      true);
end;

class procedure TTools.HookedOnMouseLeaveHandler(Sender: TObject);
var
  SourceControl: TControl;
  DestControl: TControl;
begin
  SourceControl := Sender as TControl;

  FHookedOnMouseLeaveHandlerDict.TryGetValue(SourceControl, DestControl);

  if Assigned(DestControl) then
    TTools.GlowEffectActivated(
      GLOW_EFFECT_IDENT,
      DestControl,
      false);
end;

class procedure TTools.DoClosePleaseWaitMessageBox(
  Sender: TObject; var Action: TCloseAction);
begin
  FPleaseWaitMessageBoxRef := nil;
end;

class function TTools.GetCryptoKey: String;
var
  TF: TextFile;
  FileName: String;
  Key: String;
begin
  Result := INSECURE_DEFAULT_CRYPTO_KEY;
  FileName := CRYPTO_KEY_FILE_NAME;

  if not FileExists(FileName) then
  begin
    ShowMessage('"CryptoKey" file not found');
    ShowMessage('The default key will be used');

    Exit;
  end;

  AssignFile(TF, FileName);
  {$I+}
  try
    Reset(TF);
    try
      Readln(TF, Key);
    finally
      CloseFile(TF);
    end;
  except
    raise Exception.CreateFmt('Error reading file "%s"', [FileName]);
  end;
  {$I-}

  Result := Trim(Key);
end;

class function TTools.LeafeToControl(const ALeafe: TLeafe): TControl;
begin
  Result := nil;
  case TState.Leafe of
    liTopLeft:
    begin
      Result := MainForm.TopLeftControl;
    end;
    liTopRigth:
    begin
      Result := MainForm.TopRightControl;
    end;
    liBottomLeft:
    begin
      Result := MainForm.BottomLeftControl;
    end;
    liBottomRight:
    begin
      Result := MainForm.BottomRightControl;
    end;
  end;
end;

class function TTools.ControlToLeafe(const AControl: TControl): TLeafe;
begin
  Result := TLeafe.liNone;
  if AControl = MainForm.TopLeftControl then
    Result := TLeafe.liTopLeft
  else
  if AControl = MainForm.TopRightControl then
    Result := TLeafe.liTopRigth
  else
  if AControl = MainForm.BottomLeftControl then
    Result := TLeafe.liBottomLeft
  else
  if AControl = MainForm.BottomRightControl then
    Result := TLeafe.liBottomRight;
end;

class function TTools.SetOfPathsIndexToControl(const ASetOfPathsIndex: Integer): TControl;
begin
  Result := nil;

  case ASetOfPathsIndex of
    0:
      Result := MainForm.SetOfPathsNumber1Control;
    1:
      Result := MainForm.SetOfPathsNumber2Control;
    2:
      Result := MainForm.SetOfPathsNumber3Control;
    3:
      Result := MainForm.SetOfPathsNumber4Control;
  end;
end;

class function TTools.ControlToSetOfPathsIndex(const AControl: TControl): Integer;
begin
  Result := 0;

  if AControl = MainForm.SetOfPathsNumber1Control then
    Result := 0
  else
  if AControl = MainForm.SetOfPathsNumber2Control then
    Result := 1
  else
  if AControl = MainForm.SetOfPathsNumber3Control then
    Result := 2
  else
  if AControl = MainForm.SetOfPathsNumber4Control then
    Result := 3;
end;

class procedure TTools.SetLeafePath(
  const AControl: TControl;
  const ADestPath: String);
var
  LeafeControl: TControl;
  PathIndex: Integer;
begin
  LeafeControl := AControl as TControl;
  PathIndex := PathIndexByLeafControl(LeafeControl);
  TState.SetOfPaths[TState.SetOfPathsIndex][PathIndex] := ADestPath;
  DisplayLeafPath(LeafeControl, ADestPath);
end;

class function TTools.GetLeafePath(const AControl: TControl): String;
var
  LeafeControl: TControl;
  PathIndex: Integer;
  Path: String;
begin
  Result := '';
  LeafeControl := AControl as TControl;
  PathIndex := PathIndexByLeafControl(LeafeControl);
  Path := TState.SetOfPaths[TState.SetOfPathsIndex][PathIndex];
  if Path.IsEmpty then
    Exit;
  Result := Concat(Path, PATH_SPLITTER);
end;

class procedure TTools.ChooseDestinationPath(const AControl: TControl);
var
  DestPath: String;
begin
  if not Assigned(AControl) then
    raise Exception.
      Create('TTools.SetDestinationPath -> AControl in nil');

  SelectDirectory('Choose folder:', '', DestPath);

  if DestPath.IsEmpty then
    Exit;

  SetLeafePath(AControl, DestPath);
end;

class procedure TTools.SetLeafeEmptyPath(const AControl: TControl);
begin
  if not Assigned(AControl) then
    raise Exception.
      Create('TTools.SetLeafeEmptyPath -> AControl in nil');

  SetLeafePath(AControl, '');
end;

class function TTools.ChooseMainFolder: String;
var
  Path: String;
begin
  Result := '';

  SelectDirectory('Choose folder:', '', Path);

  if Path.IsEmpty then
    Exit;

  Result := Concat(Path, PATH_SPLITTER);
end;

class procedure TTools.FillPaths(const ASetOfPathIndex: Integer);
var
  Paths: TPaths;
  PathIndex: Integer;
  Path: String;
begin
  Paths := TState.SetOfPaths[ASetOfPathIndex];
  for PathIndex := 0 to 3 do
  begin
    Path := Paths[PathIndex];
    DisplayLeafPath(LeafeControlByPathIndex(PathIndex), Path);
  end;
end;

class procedure TTools.GlowEffectActivated(
  const AGlowEffectName: String;
  const AControl: TControl;
  const AActivated: Boolean);
begin
  TControlTools.ComponentEnumerator(
    AControl,
    procedure (const AInnerComponent: TComponent; var ABreak: Boolean)
    var
      GlowEffect: TInnerGlowEffect;
    begin
      if AInnerComponent.Name = AGlowEffectName then
      begin
        GlowEffect := TInnerGlowEffect(AInnerComponent);
        GlowEffect.Enabled := AActivated;
        GlowEffect.UpdateParentEffects;

        ABreak := true;
      end;
    end
  );
end;

class procedure TTools.CreateHeighlightFailThread(const AControl: TControl);
begin
  MainForm.ThreadFactory.CreateInlineThread(
    'HeighlightFailThread',
    procedure (const AThread: TThreadExt)
    var
      Control: TControl;
      Count: Integer;
    begin
      Control := AControl;
      Count := 20;

      AThread.Queue(nil,
        procedure
        begin
          TTools.GlowEffectActivated(
            FAIL_HEIGHLIGTH_GLOW_EFFECT_IDENT,
            Control,
            true);
        end
      );

      while (Count > 0) and not AThread.Terminated do
      begin
        Dec(Count);

        Sleep(100);
      end;

      AThread.Queue(nil,
        procedure
        begin
          TTools.GlowEffectActivated(
            FAIL_HEIGHLIGTH_GLOW_EFFECT_IDENT,
            Control,
            false);
        end
      );
    end
  );
end;

class function TTools.CopyComposition(
  const APathFrom: String; const APathTo: String): Boolean;
var
  FileName: String;
  PathTo: String;
begin
  Result := false;
  FileName := ExtractFileName(APathFrom);
  PathTo := Concat(APathTo, PATH_SPLITTER, FileName);
  if TFileTools.CopyFile(APathFrom, PathTo, TCopyFileAction.caRename) = crOk then
    Result := true;
end;

class function TTools.MoveComposition(
  const APathFrom: String; const APathTo: String): Boolean;
var
  FileName: String;
  PathTo: String;
begin
  Result := false;
  FileName := ExtractFileName(APathFrom);
  PathTo := Concat(APathTo, PATH_SPLITTER, FileName);
  if TFileTools.MoveFile(APathFrom, PathTo, TCopyFileAction.caRename) = crOk then
  begin
    if Assigned(PlayListForm) then
      PlayListForm.DeleteFrame(APathFrom);

    Result := true;
  end;
end;

class function TTools.IsMouseOverControl(
  const AControl: TControl): Boolean;
var
  MousePoint: TPoint;
  LocalMousePoint: TPointF;
  RectF: TRectF;
  BitMapData: TBitMapData;
  GetBitMapResult: Boolean;
  Control: TControl;
begin
  Result := false;

  if AControl = nil then
    Exit;

  Control := AControl;

  GetCursorPos(MousePoint);

  LocalMousePoint := TPointF.Create(MousePoint);
  LocalMousePoint := MainForm.ScreenToClient(LocalMousePoint);
  LocalMousePoint := AControl.AbsoluteToLocal(LocalMousePoint);

  RectF  := TRectF.Create(MainForm.ClientToScreen(Control.LocalToAbsolute(Control.ClipRect.TopLeft)),
                          MainForm.ClientToScreen(Control.LocalToAbsolute(Control.ClipRect.BottomRight)));

  if not RectF.IsEmpty then
    if RectF.Contains(MousePoint) then
    begin
      GetBitMapResult := false;

      if Control is TShape then
        GetBitMapResult :=
          TShape(Control).Fill.Bitmap.Bitmap.Map(TMapAccess.Read, BitMapData);

      if GetBitMapResult then
        if BitMapData.
          GetPixel(Trunc(localMousePoint.X), Trunc(localMousePoint.Y)) <> 0
        then
          Result := true;
    end;
end;

//class function TTools.CheckPath(const APath: String): Boolean;
//begin
//  Result := DBAccess.CheckPath(APath);
//end;

class procedure TTools.InsertPlayItemsListToDB(
  const APlayItemsList: TPlayItemsList);
begin
  FDBAccess.InsertIntoCatalogTable(APlayItemsList);
end;

class procedure TTools.DeletePlayItemsListFromDB(
  const APlayItemsList: TPlayItemsList);
begin
  FDBAccess.DeleteFromCatalogTable(APlayItemsList);
end;

class procedure TTools.SelectPlayItemsListFromDB(
  const AMainPath: String;
  const APlayItemsList: TPlayItemsList;
  const ADuplicateMode: Boolean);
begin
  FDBAccess.SelectFromCatalogTable(
    AMainPath,
    APlayItemsList,
    ADuplicateMode);
end;

class function TTools.LeafePath(const AControl: TControl): String;
begin
  Result := GetLeafePath(AControl);
end;

class procedure TTools.OnMouseEnterHook(
  const ASourceControl: TControl;
  const ADestControl: TControl);
begin
  ASourceControl.OnMouseEnter := HookedOnMouseEnterHandler;

  FHookedOnMouseEnterHandlerDict.Add(ASourceControl, ADestControl);
end;

class procedure TTools.OnMouseLeaveHook(
  const ASourceControl: TControl;
  const ADestControl: TControl);
begin
  ASourceControl.OnMouseLeave := HookedOnMouseLeaveHandler;

  FHookedOnMouseLeaveHandlerDict.Add(ASourceControl, ADestControl);
end;

class procedure TTools.OnMouseDownkHook(
  const ASourceControl: TControl;
  const ADestControl: TControl);
begin
  ASourceControl.OnMouseDown := ADestControl.OnMouseDown;
end;

class function TTools.ShowPleaseWaitMessageBox: TMessageBoxForm;
var
  Msg: String;
begin
  FPleaseWaitMessageBoxRef :=
    TMessageBox.ShowCancel('', 'Please wait...');
  Msg := 'Scanning...';
  FPleaseWaitMessageBoxRef.ChangeMessage(Msg);
  FPleaseWaitMessageBoxRef.OnClose := DoClosePleaseWaitMessageBox;
  FPleaseWaitMessageBoxRef.OnModalResultProcRef :=
    procedure (const AModalResult: TModalResult)
    begin
      if AModalResult = mrCancel then
        TPlayController.PlayList.BreakReloadPlayListByFileNames;
    end;

  Result := FPleaseWaitMessageBoxRef;
end;

class procedure TTools.HidePleaseWaitMessageBox;
begin
  TMessageBox.Hide(FPleaseWaitMessageBoxRef);
  FPleaseWaitMessageBoxRef := nil;
end;

class procedure TTools.ChangeMessageForPleaseWaitMessageBox(
  const AMessage: String);
begin
  if not Assigned(FPleaseWaitMessageBoxRef) then
    Exit;

  FPleaseWaitMessageBoxRef.ChangeMessage(AMessage);
end;

class function TTools.PasswordToCryptHash(const APassword: String): String;
begin
  TState.RCPasswordHash :=
    TCryptoUtils.GetStringHash(
      TCryptoUtils.EncryptString(APassword, GetCryptoKey)
    );

  TState.SaveConfig;
end;

class function TTools.SetRCPort(const ARCPort: String): String;
begin
  if not TCommonTools.CheckCorrectPort(ARCPort) then
    Exit;

  TState.RCPort := Word(ARCPort.ToInteger);
  MainForm.UpdateRCPort(TState.RCPort);

  TState.SaveConfig;
end;

class function TTools.CheckRCLogin(const ALogin: String): Boolean;
begin
  Result := ALogin = TCryptoUtils.EncryptString('Melomaniac', TTools.GetCryptoKey);
end;

class function TTools.CheckRCPassword(const APassword: String): Boolean;
begin
  Result := TState.RCPasswordHash = TCryptoUtils.GetStringHash(APassword);
end;

class procedure TTools.MoveToTrash(const AFileName: String);
begin
  if not DirectoryExists(TRASH_DIR_NAME) then
    TDirectory.CreateDirectory(TRASH_DIR_NAME);

  TFileTools.MoveFile(
    AFileName, TRASH_DIR_NAME + '\' + ExtractFileName(AFileName), caRename);
end;

class procedure TTools.HeighlightChangeView(const AOn: Boolean);
begin
  TTools.GlowEffectActivated(
    HEIGHLIGTH_GLOW_EFFECT_IDENT,
    MainForm.ChangeViewControl,
    AOn);
end;

class procedure TTools.HeighlightCopyMode;
begin
  if TState.CopyMode = cmCopy then
  begin
    TTools.GlowEffectActivated(
      HEIGHLIGTH_GLOW_EFFECT_IDENT,
      MainForm.CopyModeControl,
      true);
    TTools.GlowEffectActivated(
      HEIGHLIGTH_GLOW_EFFECT_IDENT,
      MainForm.MoveModeControl,
      false);
  end
  else
  if TState.CopyMode = cmMove then
  begin
    TTools.GlowEffectActivated(
      HEIGHLIGTH_GLOW_EFFECT_IDENT,
      MainForm.CopyModeControl,
      false);
    TTools.GlowEffectActivated(
      HEIGHLIGTH_GLOW_EFFECT_IDENT,
      MainForm.MoveModeControl,
      true);
  end
  else
  if TState.CopyMode = cmNone then
  begin
    TTools.GlowEffectActivated(
      HEIGHLIGTH_GLOW_EFFECT_IDENT,
      MainForm.CopyModeControl,
      false);
    TTools.GlowEffectActivated(
      HEIGHLIGTH_GLOW_EFFECT_IDENT,
      MainForm.MoveModeControl,
      false)
  end;
end;

class procedure TTools.HeighlightMarkMode;
begin
  TTools.GlowEffectActivated(
    HEIGHLIGTH_GLOW_EFFECT_IDENT,
    MainForm.MarkModeControl,
    TState.MarkMode);
end;

class procedure TTools.OffHeighlight(const AControlsArray: array of TControl);
var
  i: Integer;
begin
  for i := 0 to Pred(Length(AControlsArray)) do
  begin
    TTools.GlowEffectActivated(
      HEIGHLIGTH_GLOW_EFFECT_IDENT,
      AControlsArray[i],
      false);
  end;
end;

class procedure TTools.HeighlightLeafe;

  procedure _HeighlightOff(const AControlsArray: array of TControl);
  var
    i: Integer;
  begin
    for i := 0 to Pred(Length(AControlsArray)) do
    begin
      TTools.GlowEffectActivated(
        HEIGHLIGTH_GLOW_EFFECT_IDENT,
        AControlsArray[i],
        false);
    end;
  end;

var
  LeafeControl: TControl;
begin
  _HeighlightOff([
    MainForm.TopLeftControl,
    MainForm.TopRightControl,
    MainForm.BottomLeftControl,
    MainForm.BottomRightControl
  ]);

  LeafeControl := TTools.LeafeToControl(TState.Leafe);
  if Assigned(LeafeControl) then
    TTools.GlowEffectActivated(
      HEIGHLIGTH_GLOW_EFFECT_IDENT,
      LeafeControl,
      true);
end;

class procedure TTools.HeighlightDuplicateMode;
begin
  TTools.GlowEffectActivated(
    HEIGHLIGTH_GLOW_EFFECT_IDENT,
    MainForm.DuplicateModeControl,
    TState.DuplicateMode);
end;

class procedure TTools.HeighlightFail(const AControl: TControl);
var
  ThreadName: String;
  Thread: TThreadExt;
  HeighlightFailThread: THeighlightFailThread;
begin
//  TLogger.AddLog('*** TPlayController.HeighlightFail Enter');

  ThreadName := Concat('THeighlightFailThread', AControl.Name);
  Thread := MainForm.ThreadFactory.FindThread(ThreadName);
  if Assigned(Thread) then
  begin
    HeighlightFailThread := Thread as THeighlightFailThread;
    if not HeighlightFailThread.Terminated then
    begin
      HeighlightFailThread.OnAfterDestroyProcRef :=
        procedure
        begin
          THeighlightFailThread.Create(
            MainForm.ThreadFactory,
            ThreadName,
            AControl);
        end;
      HeighlightFailThread.Terminate;
      HeighlightFailThread.UnHoldThread;
    end;
  end
  else
    THeighlightFailThread.Create(
      MainForm.ThreadFactory,
      ThreadName,
      AControl);

//  TLogger.AddLog('*** TPlayController.HeighlightFail Leave');
end;

class procedure TTools.HeighlightSetOfPaths;
var
  SetOfPathsControl: TControl;
begin
  OffHeighlight([
    MainForm.SetOfPathsNumber1Control,
    MainForm.SetOfPathsNumber2Control,
    MainForm.SetOfPathsNumber3Control,
    MainForm.SetOfPathsNumber4Control
  ]);

  SetOfPathsControl := TTools.SetOfPathsIndexToControl(TState.SetOfPathsIndex);
  if Assigned(SetOfPathsControl) then
    TTools.GlowEffectActivated(
      HEIGHLIGTH_GLOW_EFFECT_IDENT,
      SetOfPathsControl,
      true);
end;


end.

