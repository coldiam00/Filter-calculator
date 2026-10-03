; Установщик Windows (#189): Inno Setup 6.
;
; Сборка (из корня репозитория, после `flutter build windows --release`):
;   ISCC /DAppVersion=2.5.0 /DAppBuild=11 windows\installer\setup.iss
; Версию передаёт CI из pubspec.yaml (version: X.Y.Z+BUILD) — отдельного
; номера версии здесь нет.
;
; Решения (#174, #189):
; - установка ДЛЯ ТЕКУЩЕГО ПОЛЬЗОВАТЕЛЯ без прав администратора, в
;   {userpf} = %LOCALAPPDATA%\Programs: данные программы лежат в папке
;   base рядом с .exe, а в Program Files обычная программа писать не может.
;   Переключение на установку для всех запрещено: директива
;   PrivilegesRequiredOverridesAllowed НЕ задаётся;
; - AppId фиксирован и НЕ МЕНЯЕТСЯ НИКОГДА: по нему обновление находит
;   прежнюю установку (ту же папку — значит, и ту же base);
; - удаление и переустановка НЕ трогают base\: в скрипте нет
;   [UninstallDelete], установщик не кладёт файлов в base (исключена из
;   [Files], даже если в папке сборки она появилась от пробного запуска).
;   Деинсталлятор Inno удаляет только установленные им файлы — base\ и
;   папка программы с ней остаются.

#ifndef AppVersion
  #error Не задана версия: ISCC /DAppVersion=X.Y.Z (из pubspec.yaml)
#endif
#ifndef AppBuild
  #define AppBuild "0"
#endif
#ifndef ReleaseDir
  #define ReleaseDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\build\installer"
#endif

#define AppName "Калькулятор фильтров"
#define AppExe "filter_calculator.exe"

[Setup]
AppId={{DDF0CA75-A0DE-47B4-85FF-1C9669D7C571}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
VersionInfoVersion={#AppVersion}.{#AppBuild}
VersionInfoProductName={#AppName}
VersionInfoDescription={#AppName} — установщик
DefaultDirName={userpf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename=filter-calculator-{#AppVersion}-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
UninstallDisplayName={#AppName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ShowLanguageDialog=no

[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; Вся папка Release, кроме base\ — данные пользователя установщик не кладёт
; и не перезаписывает.
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Excludes: "\base,\base\*"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
