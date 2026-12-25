#!/bin/bash
set -eu
mkdir -p "$1"
ffmpeg -nostdin -loglevel error -y -f lavfi -i testsrc2=size=960x540:rate=24 -t 6 -an -c:v libx264 -preset veryfast -pix_fmt yuv420p -movflags +faststart "$1/landscape.mp4"
ffmpeg -nostdin -loglevel error -y -f lavfi -i testsrc2=size=360x640:rate=30 -t 3 -an -c:v libx265 -preset ultrafast -x265-params log-level=error:pools=2 -tag:v hvc1 -pix_fmt yuv420p "$1/portrait.mp4"
