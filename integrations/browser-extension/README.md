# Send to Shizzle — first local browser extension

This Manifest V3 extension adds a toolbar button and a **Send to Shizzle**
right-click action for YouTube pages/links. It opens the local queue with the
chosen URL filled in. Press **Download** there to begin. The local page does not
automatically download arbitrary links supplied through its address bar.

Start the [Docker downloader](../../ingest/README.md) first. In Chrome or Edge:

1. Open `chrome://extensions` or `edge://extensions`.
2. Enable Developer mode and choose **Load unpacked**.
3. Select this `integrations/browser-extension` directory, then pin
   **Send to Shizzle** in the toolbar if desired.
4. Open a YouTube video and click the toolbar button, or right-click a YouTube
   link and choose **Send to Shizzle**.

The user must authorize browser setting changes when an agent loads this
unpacked development build.

Permissions: `activeTab` and `contextMenus` only. No host, cookie, storage, or
browsing-history permissions; no external scripts. The chosen link travels in
the local page's URL fragment, which the queue removes and which is not sent in
HTTP requests/access logs. The API validates the URL and persists a video ID.

This version targets the computer running Docker at `127.0.0.1:8766`. Sending
from another computer or phone will use the planned online inbox.

Run the handler/manifest check from the repository root:

```sh
node --test integrations/browser-extension/test.mjs
```
