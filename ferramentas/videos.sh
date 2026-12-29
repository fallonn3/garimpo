#!/bin/bash
# Vídeos de teste em HLS: .ts comum, fMP4 e som separado. Precisa do ffmpeg.
set -euo pipefail
D=testes/site/hls; mkdir -p $D
E=(-f lavfi -i testsrc2=s=640x360:r=30:d=5 -f lavfi -i "sine=440:r=44100:d=5")
X=(-c:v libx264 -preset veryfast -pix_fmt yuv420p -g 30 -bf 2 -c:a aac -ac 2)
H=(-f hls -hls_time 2 -hls_playlist_type vod)
ffmpeg -v error "${E[@]}" "${X[@]}" "${H[@]}" -hls_segment_filename $D/ts%d.ts $D/ts.m3u8
ffmpeg -v error "${E[@]}" "${X[@]}" "${H[@]}" -hls_segment_type fmp4 -hls_fmp4_init_filename f-init.mp4 -hls_segment_filename $D/f%d.m4s $D/fmp4.m3u8
ffmpeg -v error "${E[@]}" "${X[@]}" -an "${H[@]}" -hls_segment_filename $D/sv%d.ts $D/sv.m3u8
ffmpeg -v error "${E[@]}" "${X[@]}" -vn "${H[@]}" -hls_segment_filename $D/sa%d.ts $D/sa.m3u8
printf '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="s",NAME="pt",DEFAULT=YES,AUTOSELECT=YES,URI="sa.m3u8"\n#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=640x360,CODECS="avc1.64001e,mp4a.40.2",AUDIO="s"\nsv.m3u8\n' > $D/separado.m3u8
# Transmissão de mentira (20 minutos em pedaços de 2 s) e um clipe preto de 3 s
mkdir -p $D/vivo
ffmpeg -v error -f lavfi -i testsrc2=s=320x180:r=10:d=1200 -f lavfi -i "sine=440:r=44100:d=1200" -c:v libx264 -preset ultrafast -pix_fmt yuv420p -g 20 -sc_threshold 0 -b:v 150k -c:a aac -b:a 32k -ac 2 -f hls -hls_time 2 -hls_list_size 0 -hls_segment_filename $D/vivo/v%d.ts $D/vivo/tudo.m3u8
ffmpeg -v error -f lavfi -i color=black:s=320x180:r=10:d=3 -c:v libx264 -pix_fmt yuv420p -movflags +faststart $D/curto.mp4
ls $D
