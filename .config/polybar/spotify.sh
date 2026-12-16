#!/usr/bin/env bash

exec zscroll \
    --length 20 \
    --delay 0.2 \
    --scroll-padding "  •  " \
    --update-check true \
    --update-interval 1 \
    --eval-in-shell true \
    --scroll false \
    --match-command 'playerctl -p spotify status 2>/dev/null' \
    --match-text "^Playing$" "--before-text '  ' --scroll true" \
    --match-text "^Paused$" "--before-text '  ' --scroll false" \
    --match-text "^Stopped$" "--before-text '  ' --scroll false" \
    'playerctl -p spotify metadata --format "{{artist}} — {{title}}" 2>/dev/null || echo "Spotify closed"' \
    </dev/null
