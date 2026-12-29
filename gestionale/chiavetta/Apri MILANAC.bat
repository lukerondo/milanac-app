@echo off
rem MILANAC, gestionale delle partite: l'avvio.
rem Prende dai Download i resoconti e la rosa, elenca i video e i PDF della chiavetta, apre la pagina.
rem Non installa niente, non cancella i tuoi file, non va su internet.
rem Solo comandi di base di Windows e solo lettere senza accento: cosi funziona su ogni PC.
setlocal EnableExtensions DisableDelayedExpansion
title MILANAC
set "CASA=%~dp0"
set "DISCO=%~d0"
set "QUI=%~dp0MILANAC"
set "DATI=%QUI%\Dati"
if not exist "%QUI%\Gestionale.html" goto manca

chcp 65001 >nul
echo.
echo   MILANAC, gestionale delle partite
echo   Leggo i video e i resoconti. Un attimo...

for %%D in (Dati Resoconti Tattiche Rosa Regolamento Video) do if not exist "%QUI%\%%D\" md "%QUI%\%%D" 2>nul
2>nul (>"%DATI%\elenco.tmp" echo prova) || goto protetta

rem --- Dai Download: solo i file nostri, solo se sono nuovi o piu recenti.
set "SCARICATI="
for /f "tokens=2,*" %%A in ('reg query "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders" /v "{374DE290-123F-4565-9164-39C4925E467B}" 2^>nul ^| findstr "REG_"') do set "SCARICATI=%%B"
if not defined SCARICATI set "SCARICATI=%USERPROFILE%\Downloads"
if not exist "%SCARICATI%\" set "SCARICATI=%USERPROFILE%\Downloads"
type nul >"%DATI%\copiati.tmp"
for %%F in ("%SCARICATI%\Resoconto MILANAC*.pdf") do xcopy /d /y "%%~fF" "%QUI%\Resoconti\" 2>nul <nul | findstr /i /e ".pdf" >>"%DATI%\copiati.tmp"
for %%F in ("%SCARICATI%\Rosa MILANAC*.json") do xcopy /d /y "%%~fF" "%QUI%\Rosa\" 2>nul <nul | findstr /i /e ".json" >>"%DATI%\copiati.tmp"

rem --- L'elenco: prima in un file di prova, poi al suo posto, cosi non resta mai a meta.
set "LIBERO="
for /f "tokens=3" %%A in ('dir /-c "%DISCO%\" 2^>nul') do set "LIBERO=%%A"
if defined LIBERO for /f "delims=0123456789" %%X in ("%LIBERO%") do set "LIBERO="
call :elenca >"%DATI%\elenco.tmp" 2>nul
move /y "%DATI%\elenco.tmp" "%DATI%\elenco.js" >nul

rem --- La rosa piu recente, le modifiche salvate dalla pagina, il regolamento scritto da te.
set "DA="
for /f "delims=" %%F in ('dir /b /a-d /o-d "%QUI%\Rosa\*.json" 2^>nul') do if not defined DA set "DA=%QUI%\Rosa\%%F"
set "COSA=MILANAC_ROSA"
set "FILE=rosa"
call :impacca
set "DA=%DATI%\modifiche.json"
set "COSA=MILANAC_MODIFICHE"
set "FILE=modifiche"
call :impacca
set "DA=%QUI%\Regolamento\regolamento.txt"
set "COSA=MILANAC_REGOLAMENTO_SUO"
set "FILE=regolamento"
call :impacca
del "%DATI%\*.tmp" 2>nul

rem --- La pagina, in una finestra tutta sua con Chrome o con Edge.
:apri
if defined MILANAC_PROVA exit /b 0
set "PAGINA=%QUI%\Gestionale.html"
set "BROWSER="
for %%B in (chrome.exe msedge.exe) do for %%K in (HKCU HKLM) do if not defined BROWSER reg query "%%K\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\%%B" /ve >nul 2>nul && set "BROWSER=%%B"
if not "%PAGINA:#=%"=="%PAGINA%" set "BROWSER="
if defined BROWSER (start "" %BROWSER% --app="file:///%PAGINA:\=/%" --start-maximized --no-first-run) else start "" "%PAGINA%"
exit /b 0

:elenca
echo window.MILANAC_CARTELLA=function(){/*
for %%C in ("%CASA%.") do echo @radice %%~fC
echo @libero %LIBERO%
if exist "%QUI%\Regolamento\regolamento.txt" echo @regolamento
echo @video
for /r "%CASA%." %%F in (*.mp4 *.webm *.mov *.m4v *.mkv) do echo %%~zF^|%%~tF^|%%~fF
if /i not "%CASA%"=="%DISCO%\" if exist "%DISCO%\PS5\" for /r "%DISCO%\PS5" %%F in (*.mp4 *.webm *.mov *.m4v *.mkv) do echo %%~zF^|%%~tF^|%%~fF
echo @resoconti
for /r "%QUI%\Resoconti" %%F in (*.pdf) do (
  echo %%~zF^|%%~tF^|%%~fF
  findstr /b /c:"%%MILANAC-DATI:" "%%~fF"
)
echo @tattiche
for /r "%QUI%\Tattiche" %%F in (*.pdf) do echo %%~zF^|%%~tF^|%%~fF
echo @nuovi
for /f "usebackq delims=" %%L in ("%DATI%\copiati.tmp") do echo %%~nxL
echo */};
exit /b

:impacca
del "%DATI%\%FILE%.js" 2>nul
if not defined DA exit /b
if not exist "%DA%" exit /b
>"%DATI%\testa.tmp" echo window.%COSA%=function(){/*
>"%DATI%\coda.tmp" echo.
>>"%DATI%\coda.tmp" echo */};
copy /b /y "%DATI%\testa.tmp"+"%DA%"+"%DATI%\coda.tmp" "%DATI%\%FILE%.js" >nul
exit /b

:manca
echo.
echo   Prima estrai tutto lo zip: tasto destro sullo zip, "Estrai tutto", e scegli la chiavetta.
echo   Poi apri da quella cartella "Apri MILANAC".
echo.
pause
exit /b 1

:protetta
echo.
echo   Non riesco a scrivere sulla chiavetta: apro il gestionale con l'ultimo elenco.
echo   Controlla che non sia piena e che non abbia la levetta di blocco inserita.
echo.
pause
goto apri
