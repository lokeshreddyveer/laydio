package com.laydio.music

/** Answers from the Swift engine. Called on the main thread. */
fun interface Reply {
    fun reply(ok: Boolean, json: ByteArray)
}

object Native {
    init {
        System.loadLibrary("LaydioCore")
        System.loadLibrary("LaydioJNI")
    }

    external fun start(directory: ByteArray, certificates: ByteArray)
    external fun pump()
    external fun sources(callback: Reply)
    external fun setSource(id: ByteArray, enabled: Boolean)
    external fun search(query: ByteArray, callback: Reply)
    external fun stream(track: ByteArray, callback: Reply)
    external fun call(method: ByteArray, arguments: ByteArray, callback: Reply)
}
