"use strict";

// The PC sends no payload. Neither a request ID nor a private link is needed.
self.addEventListener("push", event => {
    event.waitUntil(self.registration.showNotification("Jeebis Remote", {
        body: "PC で承認待ちの操作があります。",
        lang: "ja",
        tag: "tide-approval",
        renotify: true
    }));
});

self.addEventListener("notificationclick", event => {
    event.notification.close();
    // Always ask the PC for the current operation through the regular page.
    event.waitUntil(self.clients.openWindow(self.location.origin + "/"));
});
