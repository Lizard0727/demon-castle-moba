#!/usr/bin/env bash
# In-game event trailer: any video -> Ogg Theora + Vorbis (the format Godot's VideoStreamPlayer plays).
#   tools/make_event_video.sh SRC.mp4 assets/video/nexus_trailer.ogv [video_bitrate=700k] [height=480]
# 90 s at 700k / 480p is about 9 MB in the install package; 1000k / 720p about 12-13 MB.
set -euo pipefail
src="$1"; out="$2"; br="${3:-700k}"; h="${4:-480}"
ffmpeg -hide_banner -loglevel error -y -i "$src" -vf "scale=-2:${h}" -c:v libtheora -b:v "$br" -g 48 \
	-c:a libvorbis -q:a 3 -ar 44100 "$out"
ls -la "$out"
