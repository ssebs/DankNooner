@echo off
rem Converts a Movie Maker AVI to MP4 (1170px H.265 10-bit NVENC + AAC) and a GIF under 5 MB
rem for the Steam store page (12s max for animations, Steam transcodes MP4s up to 100 MB). Usage: convert.bat [input.avi]
setlocal
set "IN=%~1"
if "%IN%"=="" set "IN=%~dp0DankNoonerRecording.avi"
for %%F in ("%IN%") do set "OUT=%%~dpnF"
set MAXBYTES=5000000
rem Movie Maker AVIs are full range BT.601.
set "SCALE=in_range=pc:in_color_matrix=bt601:flags=lanczos+accurate_rnd+full_chroma_int+full_chroma_inp"

ffmpeg -v error -y -i "%IN%" -vf "scale=1170:-2:%SCALE%:out_range=tv:out_color_matrix=bt709,format=p010le,setparams=range=tv:colorspace=bt709:color_primaries=bt709:color_trc=bt709" -c:v hevc_nvenc -preset p7 -tune hq -rc vbr -cq 12 -b:v 0 -spatial-aq 1 -tag:v hvc1 -c:a aac -b:a 320k -movflags +faststart "%OUT%.mp4"
echo Wrote %OUT%.mp4

rem GIF presets "width fps" run best to smallest; the first one under MAXBYTES wins.
for %%P in ("600 15" "480 20" "480 15" "480 12" "400 15" "400 12" "320 12" "320 10") do call :gif %%~P && goto :eof
echo WARNING: no GIF preset fit under %MAXBYTES% bytes, trim the clip.
exit /b 1

:gif
echo Trying GIF %1px %2fps...
ffmpeg -v error -y -i "%IN%" -vf "fps=%2,scale=%1:-2:%SCALE%,format=rgb24,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle" -loop 0 "%OUT%.gif" || exit /b 1
call :fits "%OUT%.gif"
exit /b %errorlevel%

:fits
if %~z1 gtr %MAXBYTES% exit /b 1
echo Wrote %~1 (%~z1 bytes)
exit /b 0
