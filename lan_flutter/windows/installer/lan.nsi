; lan 游戏启动器 - Windows x64 安装包脚本
; 用法：makensis.exe /DAPP_VERSION=0.1.0 lan.nsi
; 产物：dist\_build\lan-<版本>-windows-x64-setup.exe
;
; 设计取舍：
; - RequestExecutionLevel user：装到 %LOCALAPPDATA%\Programs\lan，不需要管理员权限，
;   也不会触发 UAC（用户双击就能装，卸载同样不需要提权）。
; - 卸载时默认保留 %APPDATA%\LanGameLauncher（游戏库数据），由用户选择是否一并删除。

Unicode true
ManifestDPIAware true

!include "MUI2.nsh"
!include "FileFunc.nsh"
!include "LogicLib.nsh"

!ifndef APP_VERSION
  !define APP_VERSION "0.1.0"
!endif

!define APP_NAME        "lan"
!define APP_DISPLAY     "lan 游戏启动器"
!define APP_PUBLISHER   "Surface-zhang"
!define APP_EXE         "lan.exe"
!define APP_PLATFORM    "Windows x64"
!define APP_REGKEY      "Software\Microsoft\Windows\CurrentVersion\Uninstall\lan"
!define APP_DATA_DIR    "$APPDATA\LanGameLauncher"

!define HERE "${__FILEDIR__}"
!define SRC  "${HERE}\..\..\build\windows\x64\runner\Release"
!define OUTDIR "${HERE}\..\..\..\lan\dist\_build"

Name "${APP_DISPLAY} ${APP_VERSION} (${APP_PLATFORM})"
OutFile "${OUTDIR}\lan-${APP_VERSION}-windows-x64-setup.exe"
InstallDir "$LOCALAPPDATA\Programs\lan"
InstallDirRegKey HKCU "Software\lan" "InstallDir"
RequestExecutionLevel user
SetCompressor /SOLID lzma
SetCompressorDictSize 32
BrandingText "${APP_DISPLAY} ${APP_VERSION} - ${APP_PLATFORM}"

VIProductVersion "${APP_VERSION}.0"
VIAddVersionKey /LANG=2052 "ProductName"     "${APP_DISPLAY}"
VIAddVersionKey /LANG=2052 "ProductVersion"  "${APP_VERSION}"
VIAddVersionKey /LANG=2052 "FileDescription" "lan 游戏启动器 安装程序 (${APP_PLATFORM})"
VIAddVersionKey /LANG=2052 "FileVersion"     "${APP_VERSION}.0"
VIAddVersionKey /LANG=2052 "CompanyName"     "${APP_PUBLISHER}"
VIAddVersionKey /LANG=2052 "LegalCopyright"  "MIT License"

!define MUI_ICON   "${HERE}\..\runner\resources\app_icon.ico"
!define MUI_UNICON "${HERE}\..\runner\resources\app_icon.ico"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\${APP_EXE}"
!define MUI_FINISHPAGE_RUN_TEXT "立即运行 lan 游戏启动器"
!define MUI_FINISHPAGE_LINK "项目主页：github.com/Surface-zhang/lan"
!define MUI_FINISHPAGE_LINK_LOCATION "https://github.com/Surface-zhang/lan"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "English"

; ---------- 主体 ----------
Section "lan 游戏启动器（必需）" SecMain
  SectionIn RO
  SetShellVarContext current
  SetOutPath "$INSTDIR"

  ; 先结束正在运行的实例，避免覆盖 lan.exe 失败
  nsExec::Exec 'taskkill /F /IM ${APP_EXE}'
  Pop $0
  Sleep 400

  File "${SRC}\${APP_EXE}"
  File "${SRC}\flutter_windows.dll"
  File /nonfatal "${SRC}\native_assets.json"
  SetOutPath "$INSTDIR\data"
  File /r "${SRC}\data\*.*"
  SetOutPath "$INSTDIR\sidecar"
  File /r "${SRC}\sidecar\*.*"

  WriteRegStr HKCU "Software\lan" "InstallDir" "$INSTDIR"
  WriteUninstaller "$INSTDIR\uninstall.exe"

  CreateDirectory "$SMPROGRAMS\lan"
  CreateShortcut "$SMPROGRAMS\lan\lan 游戏启动器.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\${APP_EXE}" 0
  CreateShortcut "$SMPROGRAMS\lan\卸载 lan.lnk" "$INSTDIR\uninstall.exe"

  ; 控制面板 -> 程序和功能
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  IntFmt $0 "0x%08X" $0
  WriteRegStr   HKCU "${APP_REGKEY}" "DisplayName"     "${APP_DISPLAY} ${APP_VERSION} (${APP_PLATFORM})"
  WriteRegStr   HKCU "${APP_REGKEY}" "DisplayIcon"     "$INSTDIR\${APP_EXE}"
  WriteRegStr   HKCU "${APP_REGKEY}" "DisplayVersion"  "${APP_VERSION}"
  WriteRegStr   HKCU "${APP_REGKEY}" "Publisher"       "${APP_PUBLISHER}"
  WriteRegStr   HKCU "${APP_REGKEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr   HKCU "${APP_REGKEY}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegStr   HKCU "${APP_REGKEY}" "QuietUninstallString" '"$INSTDIR\uninstall.exe" /S'
  WriteRegDWORD HKCU "${APP_REGKEY}" "NoModify" 1
  WriteRegDWORD HKCU "${APP_REGKEY}" "NoRepair" 1
  WriteRegDWORD HKCU "${APP_REGKEY}" "EstimatedSize" "$0"
SectionEnd

Section "桌面快捷方式" SecDesktop
  SetShellVarContext current
  CreateShortcut "$DESKTOP\lan 游戏启动器.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\${APP_EXE}" 0
SectionEnd

!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SecMain} "程序本体、运行库与扫描后端，约 50 MB。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecDesktop} "在桌面创建启动图标。"
!insertmacro MUI_FUNCTION_DESCRIPTION_END

; ---------- 卸载 ----------
Section "Uninstall"
  SetShellVarContext current
  nsExec::Exec 'taskkill /F /IM ${APP_EXE}'
  Pop $0
  Sleep 400

  Delete "$INSTDIR\${APP_EXE}"
  Delete "$INSTDIR\flutter_windows.dll"
  Delete "$INSTDIR\native_assets.json"
  Delete "$INSTDIR\uninstall.exe"
  RMDir /r "$INSTDIR\data"
  RMDir /r "$INSTDIR\sidecar"
  RMDir "$INSTDIR"

  Delete "$SMPROGRAMS\lan\lan 游戏启动器.lnk"
  Delete "$SMPROGRAMS\lan\卸载 lan.lnk"
  RMDir "$SMPROGRAMS\lan"
  Delete "$DESKTOP\lan 游戏启动器.lnk"

  DeleteRegKey HKCU "Software\lan"
  DeleteRegKey HKCU "${APP_REGKEY}"

  ; 游戏库数据单独询问，卸载不该悄悄删掉用户数据
  IfFileExists "${APP_DATA_DIR}\*.*" 0 done
    MessageBox MB_YESNO|MB_ICONQUESTION \
      "是否同时删除游戏库数据？$\r$\n$\r$\n${APP_DATA_DIR}$\r$\n$\r$\n选择「否」将保留，重新安装后可直接继续使用。" \
      /SD IDNO IDNO done
    RMDir /r "${APP_DATA_DIR}"
  done:
SectionEnd
