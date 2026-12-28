# Known limits

- **Beta.** Expect rough edges; report what you find.
- **iPhone background checks are best effort.** iOS decides when an app may refresh in the background, so new-release notices can arrive late when the app is closed. The Mac checks about hourly.
- **CarPlay** is built but off until Apple grants the CarPlay (audio) entitlement.
- **Apple Watch** controls playback; it does not play music on its own.
- **Unofficial sources** can change or stop working without notice.
- **Identify song** needs the microphone to be free; it cannot start during a phone or FaceTime call.
- **Windows** is an early skeleton in `windows/`, not released.
- Hindi and Telugu wording for the newest screens has not been reviewed by a native speaker.
- **Remote control and listening rooms use a new, stronger handshake.** Devices paired with an earlier version have to be paired again, on purpose: the old pairing keys cannot be trusted. Both devices need this version to connect; an older one is told to update. A guest's id in a room is now made from a key kept on that device, so it changes once.
