@echo off
rem build-local.bat: compila o kyty_emulator deste fork (KytyPS5-Frank) neste PC, sem Qt, e copia
rem para F:\jogos\KytyPS5-builds\frank-src, uma pasta rodavel separada das builds de jogar.
rem
rem   build-local.bat           configura (so na primeira vez), compila e copia
rem   build-local.bat clean     apaga _Build\local e refaz tudo do zero
rem   build-local.bat nocopy    so compila (o exe fica em _Build\local)
rem   set KYTY_JOBS=8           muda o numero de jobs (padrao 12; vale tambem para as threads do LTO
rem                             na proxima configuracao)
rem
rem Ferramentas, todas sem admin:
rem   clang-cl e lld-link (LLVM 22)     F:\jogos\tools\llvm-22\bin
rem   CMake 4.4 e Ninja                 venv F:\jogos\tools\buildenv (o cmake.exe de verdade, de
rem                                     Lib\site-packages\cmake\data\bin: o Scripts\cmake.exe do venv
rem                                     aponta para F:\tools, que e uma junction)
rem   glslang 16.6.0                    F:\jogos\tools\glslang\bin (zip oficial; o exe e glslang.exe)
rem   headers e libs do MSVC e do SDK   VS 2022, achado pelo vswhere (KYTY_VS_DIR passa por cima)
rem
rem Flags de compilacao iguais as do build-release.bat do fork: Release, ThinLTO e
rem /clang:-march=native (esta CPU; o exe pode nao rodar numa CPU mais velha). Sem o launcher
rem (KYTY_BUILD_LAUNCHER=OFF), porque o Qt nao esta instalado. No link, no maximo KYTY_JOBS threads
rem de LTO e um cache do LTO em _Build\local\lto-cache, para o link de um build incremental nao
rem refazer o exe inteiro; nenhum dos dois muda o codigo gerado.
rem
rem Configure e build rodam com prioridade baixa (start /low), para nao atrapalhar jogo aberto.
rem A copia nunca mexe em _SaveData, _ShaderCache, _PipelineCache nem _logs da pasta de destino.
rem Se o kyty_emulator.exe de frank-src estiver aberto, o antigo vira kyty_emulator.old.exe.
setlocal EnableExtensions
cd /d "%~dp0"

if not defined KYTY_JOBS set "KYTY_JOBS=12"
set "SRC=%CD%"
set "BUILD=%SRC%\_Build\local"
set "DEST=F:\jogos\KytyPS5-builds\frank-src"
set "SEED=F:\jogos\KytyPS5-builds\frank-v0.3"
set "TOOLS=F:\jogos\tools"
set "LLVM=%TOOLS%\llvm-22\bin"
set "CMAKEBIN=%TOOLS%\buildenv\Lib\site-packages\cmake\data\bin"
set "GLSLANG=%TOOLS%\glslang\bin\glslang.exe"

for %%F in ("%LLVM%\clang-cl.exe" "%LLVM%\lld-link.exe" "%CMAKEBIN%\cmake.exe" "%TOOLS%\buildenv\Scripts\ninja.exe" "%GLSLANG%") do (
  if not exist %%F (
    echo Falta %%~F
    exit /b 1
  )
)

rem MSVC e Windows SDK do VS 2022 (o VS 2026 daqui nao tem o MSVC).
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not defined KYTY_VS_DIR if exist "%VSWHERE%" (
  for /f "usebackq delims=" %%I in (`call "%VSWHERE%" -version "[17.0,18.0)" -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "KYTY_VS_DIR=%%I"
)
if not defined KYTY_VS_DIR set "KYTY_VS_DIR=C:\Program Files\Microsoft Visual Studio\2022\Community"
if not exist "%KYTY_VS_DIR%\Common7\Tools\VsDevCmd.bat" (
  echo VS 2022 com o MSVC nao encontrado; defina KYTY_VS_DIR
  exit /b 1
)
call "%KYTY_VS_DIR%\Common7\Tools\VsDevCmd.bat" -arch=amd64 -host_arch=amd64 >nul
if errorlevel 1 exit /b 1
set "PATH=%LLVM%;%CMAKEBIN%;%TOOLS%\buildenv\Scripts;%TOOLS%\glslang\bin;%PATH%"

if /i "%~1"=="clean" if exist "%BUILD%\" (
  echo Apagando %BUILD%
  rmdir /s /q "%BUILD%"
)

rem Caminhos com barra normal para o CMake.
set "LLVM_FWD=%LLVM:\=/%"
set "GLSLANG_FWD=%GLSLANG:\=/%"
set "LTOCACHE_FWD=%BUILD:\=/%/lto-cache"

if not exist "%BUILD%\build.ninja" (
  echo [%date% %time%] configurando %BUILD%
  start "" /low /wait /b cmake -S "%SRC%" -B "%BUILD%" -G Ninja -DCMAKE_BUILD_TYPE=Release ^
    "-DCMAKE_C_COMPILER=%LLVM_FWD%/clang-cl.exe" "-DCMAKE_CXX_COMPILER=%LLVM_FWD%/clang-cl.exe" ^
    "-DCMAKE_C_FLAGS=/DWIN32 /D_WINDOWS /clang:-march=native" ^
    "-DCMAKE_CXX_FLAGS=/DWIN32 /D_WINDOWS /GR /EHsc /clang:-march=native" ^
    -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=ON ^
    "-DCMAKE_EXE_LINKER_FLAGS=/machine:x64 /opt:lldltojobs=%KYTY_JOBS% /lldltocache:%LTOCACHE_FWD% /lldltocachepolicy:cache_size_bytes=4g" ^
    -DKYTY_BUILD_LAUNCHER=OFF ^
    "-DKYTY_GLSLANG_VALIDATOR=%GLSLANG_FWD%"
  if errorlevel 1 (
    echo CONFIGURE FALHOU
    exit /b 1
  )
)

echo [%date% %time%] compilando kyty_emulator: %KYTY_JOBS% jobs, prioridade baixa
start "" /low /wait /b cmake --build "%BUILD%" --target kyty_emulator -j %KYTY_JOBS%
if errorlevel 1 (
  echo BUILD FALHOU
  exit /b 1
)
echo [%date% %time%] build ok: %BUILD%\kyty_emulator.exe
if /i "%~1"=="nocopy" exit /b 0

if not exist "%DEST%\" mkdir "%DEST%"
copy /y "%BUILD%\kyty_emulator.exe" "%DEST%\" >nul 2>&1 || call :swap_exe || (
  echo Nao consegui copiar o kyty_emulator.exe para %DEST%
  exit /b 1
)
copy /y "%BUILD%\kyty_emulator.pdb" "%DEST%\" >nul 2>&1 || echo Aviso: o kyty_emulator.pdb nao foi copiado
robocopy "%BUILD%" "%DEST%" libwinpthread-1.dll /R:1 /W:1 /NJH /NJS /NDL /NFL /NP >nul
if errorlevel 8 exit /b 1
robocopy "%BUILD%\assets" "%DEST%\assets" /E /R:1 /W:1 /NJH /NJS /NDL /NFL /NP >nul
if errorlevel 8 exit /b 1
rem O resto (launcher.exe e o Qt dele, licencas, Play.bat, README.txt) vem da release v0.3, so o
rem que falta: nada que ja esteja em frank-src e sobrescrito, e os dados de jogo ficam de fora.
if exist "%SEED%\kyty_emulator.exe" (
  robocopy "%SEED%" "%DEST%" /E /XC /XN /XO /XD _SaveData _ShaderCache _PipelineCache _logs _DownloadData _TempData _Textures /XF kyty_emulator.exe kyty_emulator.pdb kyty_emulator.old.exe kyty_log.txt *.log *.nv-gpudmp *.dmp /R:1 /W:1 /NJH /NJS /NDL /NFL /NP >nul
  if errorlevel 8 (
    echo Falhou a copia do que faltava da frank-v0.3
    exit /b 1
  )
)

rem Confere que o exe copiado abre (o --help nao toca na placa de video) e mostra o rotulo.
"%DEST%\kyty_emulator.exe" --help | findstr /b /c:"Release," /c:"Debug,"
if errorlevel 1 (
  echo O kyty_emulator.exe de %DEST% nao respondeu ao --help
  exit /b 1
)
echo [%date% %time%] pronto: %DEST%\kyty_emulator.exe
exit /b 0

:swap_exe
rem O exe de frank-src esta aberto (jogo rodando dali): o Windows deixa renomear um exe em uso.
del /f /q "%DEST%\kyty_emulator.old.exe" >nul 2>&1
ren "%DEST%\kyty_emulator.exe" kyty_emulator.old.exe || exit /b 1
echo O kyty_emulator.exe de %DEST% estava aberto: o antigo virou kyty_emulator.old.exe
copy /y "%BUILD%\kyty_emulator.exe" "%DEST%\" >nul
exit /b
