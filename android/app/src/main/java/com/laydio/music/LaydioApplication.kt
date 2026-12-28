package com.laydio.music

import android.app.Application

/** The engine starts with the process, so the playback service can be created on its own (a media controller binding to it) without the screen having opened first. */
class LaydioApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        Engine.start(applicationContext)
    }
}
