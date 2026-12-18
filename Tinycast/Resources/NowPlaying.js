ObjC.import("Foundation")

// Read only the current system session. A player can publish metadata without transport commands.
function run(options) {
    const framework = $.NSBundle.bundleWithPath("/System/Library/PrivateFrameworks/MediaRemote.framework")
    if (!framework.load) return ""
    const session = $.NSClassFromString("MRNowPlayingRequest")
    if (!session || session.isNil()) return ""
    const path = session.localNowPlayingPlayerPath
    if (!path || path.isNil()) return ""
    const client = path.client
    const item = session.localNowPlayingItem
    if (!client || client.isNil() || !item || item.isNil()) return ""

    const metadata = item.metadata
    const title = ObjC.unwrap(metadata.title)
    if (!title) return ""
    const commands = []
    const supported = session.localSupportedCommands
    for (let index = 0; index < Number(supported.count); ++index) {
        const entry = supported.objectAtIndex(index)
        if (entry.isEnabled) commands.push(entry.command)
    }

    const pid = Number(client.processIdentifier)
    const playing = session.localIsPlaying
    const result = {
        pid,
        bundleID: ObjC.unwrap(client.bundleIdentifier),
        title,
        artist: ObjC.unwrap(metadata.trackArtistName) || ObjC.unwrap(metadata.albumArtistName),
        identifier: ObjC.unwrap(item.identifier),
        artworkID: ObjC.unwrap(metadata.artworkIdentifier),
        playing,
        rate: metadata.playbackRate,
        duration: metadata.duration,
        position: metadata.calculatedPlaybackPosition,
        commands
    }
    if (options[0] === "artwork" && metadata.artworkAvailable) {
        result.artwork = coverFor(item)
    }
    if (Number(session.localNowPlayingPlayerPath.client.processIdentifier) !== pid) return ""
    return JSON.stringify(result)
}

// The metadata response usually contains only an artwork identifier.
function coverFor(item) {
    const type = $.NSClassFromString("MRNowPlayingController")
    const config = type.localRouteController.configuration
    const request = $.NSClassFromString("MRPlaybackQueueRequest").defaultPlaybackQueueRequest
    request.artworkWidth = 112
    request.artworkHeight = 112
    config.requestPlaybackQueue = true
    config.playbackQueueRequest = request
    const controller = type.alloc.initWithConfiguration(config)
    controller.beginLoadingUpdates
    try {
        for (let attempt = 0; attempt < 25; ++attempt) {
            $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.01))
            const response = controller.response
            if (!response || response.isNil()) continue
            const queue = response.playbackQueue
            if (!queue || queue.isNil()) continue
            const current = queue.contentItems.firstObject
            if (!current || current.isNil()) continue
            if (!current.identifier.isEqual(item.identifier)) return
            const artwork = current.artwork
            if (!artwork || artwork.isNil()) continue
            const data = artwork.imageData
            if (data && Number(data.length) <= 1048576) {
                return ObjC.unwrap(data.base64EncodedStringWithOptions(0))
            }
            return
        }
    } finally {
        controller.endLoadingUpdates
    }
}
