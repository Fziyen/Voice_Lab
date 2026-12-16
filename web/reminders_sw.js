// Voice Lab's practice reminders in a browser. The open app decides when a
// reminder is due and shows it through this worker (Android and installed
// iPhone web apps allow notifications only from one). Taps go back to the app.
// Registered with the scope ./reminders/, so it controls no page, and with no
// fetch handler it never touches the network.

self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('notificationclick', (event) => {
  const action = event.action || 'open';
  const body = typeof event.notification.data === 'string' ? event.notification.data : '';
  event.notification.close();
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const app = windows[0];
    if (app) {
      if (action !== 'snooze') await app.focus();
      app.postMessage({ voiceLabReminder: action, body });
    } else if (action !== 'snooze') {
      // Relative to this script: the app's own page.
      await self.clients.openWindow(new URL('./?reminder=' + action, self.location).href);
    }
  })());
});
