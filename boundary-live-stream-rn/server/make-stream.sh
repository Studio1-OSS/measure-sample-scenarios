#!/usr/bin/env bash
# Generates the looping "broadcast" the mock server streams as live HLS:
# 60 seconds of 854x480 video at about 1 Mbps, cut into 2-second segments.
# Needs ffmpeg. Output goes to server/stream/ (not committed).
set -euo pipefail
cd "$(dirname "$0")"
rm -rf stream && mkdir -p stream
FONT=$(fc-match -f '%{file}' 'DejaVu Sans:bold' 2>/dev/null || true)
FONTOPT=${FONT:+fontfile=$FONT:}
ffmpeg -loglevel error -f lavfi -i "color=c=0x1f6f3a:s=854x480:r=25:d=60" \
  -f lavfi -i "color=c=0xc9a66b:s=120x330:r=25:d=60" \
  -filter_complex "[0][1]overlay=(W-w)/2:(H-h)/2[pitch];\
[pitch]drawbox=x='mod(t*180,854)':y=228:w=18:h=18:color=0xb71c1c:t=fill,\
drawtext=${FONTOPT}text='BOUNDARY LIVE':x=24:y=20:fontsize=26:fontcolor=white,\
drawtext=${FONTOPT}text='%{pts\:hms}':x=w-tw-24:y=20:fontsize=26:fontcolor=white,\
noise=alls=12:allf=t[v]" \
  -map "[v]" -c:v libx264 -profile:v main -preset veryfast -b:v 1000k -maxrate 1100k -bufsize 2000k \
  -g 50 -keyint_min 50 -sc_threshold 0 -pix_fmt yuv420p \
  -f hls -hls_time 2 -hls_list_size 0 -hls_segment_filename 'stream/seg-%03d.ts' stream/source.m3u8
ls stream/*.ts | wc -l | xargs echo "segments:"
du -sh stream | cut -f1 | xargs echo "size:"
