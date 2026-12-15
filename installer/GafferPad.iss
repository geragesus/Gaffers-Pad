; Gaffer's Pad — установщик Inno Setup 6 (шаг 6.3 плана)
; Сборка: после `flutter build windows --release` запустить
;   "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" installer\GafferPad.iss
; На машине разработки Inno Setup не установлен — скрипт не компилировался
; здесь; первая сборка установщика — на машине с ISCC (проверить установку
; и запуск на чистой Windows перед релизом).
;
; Требования на целевой машине: Windows 10/11 x64, Microsoft Edge WebView2
; Runtime (обычно предустановлен в Windows 11; при отсутствии 3D-вид покажет
; ошибку загрузки). Подписи кода нет.

[Setup]
AppId={{8E7B1F4A-5C2D-4E6B-9A01-GAFFERSPAD01}
AppName=Gaffer's Pad
AppVersion=0.1.0
AppPublisher=Gaffer's Pad
DefaultDirName={autopf}\GaffersPad
DefaultGroupName=Gaffer's Pad
DisableProgramGroupPage=yes
OutputDir=..\build\installer
OutputBaseFilename=GaffersPad-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\gaffers_pad.exe

[Languages]
Name: "ru"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
Name: "desktopicon"
Description: "Создать ярлык на рабочем столе"
GroupDescription: "Дополнительно:"
Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"
DestDir: "{app}"
Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Gaffer's Pad"
Filename: "{app}\gaffers_pad.exe"
Name: "{autodesktop}\Gaffer's Pad"
Filename: "{app}\gaffers_pad.exe"
Tasks: desktopicon

[Run]
Filename: "{app}\gaffers_pad.exe"
Description: "Запустить Gaffer's Pad"
Flags: nowait postinstall skipifsilent
