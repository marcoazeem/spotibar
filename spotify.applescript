on run argv
    if application "/Applications/Spotify.app" is not running then return "offline"
    set actionName to item 1 of argv
    with timeout of 3 seconds
        tell application "/Applications/Spotify.app"
            if actionName is "next" then next track
            if actionName is "previous" then previous track
            if actionName is "toggle" then playpause
            if actionName is "volume" then set sound volume to (item 2 of argv as integer)
            if actionName is "seek" then set player position to (item 2 of argv as integer)
            if player state is stopped then return "idle"
            set stateText to "paused"
            if player state is playing then set stateText to "playing"
            set song to current track
            set cover to ""
            try
                set cover to artwork url of song
            end try
            return stateText & linefeed & (player position as text) & linefeed & (duration of song as text) & linefeed & (sound volume as text) & linefeed & cover & linefeed & (artist of song) & linefeed & (name of song)
        end tell
    end timeout
end run
