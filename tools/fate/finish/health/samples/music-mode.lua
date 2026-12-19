return {
    audio_cases = {
        { name = 'mp3', snapshot = { path = 'file:///music/song.mp3?token=1', real_video = false, has_audio = true } },
        { name = 'extensionless', snapshot = { path = 'C:/music/track', real_video = false, has_audio = true } },
        { name = 'extensionless-silent', snapshot = { path = 'C:/music/track', real_video = false, has_audio = false } },
        { name = 'video', snapshot = { path = 'C:/video/show.mkv', real_video = true, has_audio = true } },
        { name = 'audio-extension-with-video-track', snapshot = { path = 'C:/music/odd.mp3', real_video = true, has_audio = true } },
    },
    mode_cases = {
        { value = 'background', fallback = 'off' },
        { value = 'RANDOM', fallback = 'off' },
        { value = 'invalid', fallback = 'single' },
        { value = 'invalid', fallback = 'also-invalid' },
    },
    playlist = {
        { id = 11, filename = 'a.wav' },
        { id = 12, filename = 'b.mp3' },
        { id = 13, filename = 'c.mkv' },
        { id = 14, filename = 'd.flac' },
    },
    shuffle_input = { 'a', 'b', 'c', 'd' },
    shuffle_rng = { 3, 2, 1 },
    queue_rng = { 1, 2, 2 },
}
