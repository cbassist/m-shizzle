const queueURL = 'http://127.0.0.1:8766/';

function sendToShizzle(url) {
  // A fragment carries the link to the local page without putting it in HTTP logs.
  // The local API normalizes and validates it. No page scripts or cookies are read.
  return chrome.tabs.create({ url: url ? `${queueURL}#add=${encodeURIComponent(url)}` : queueURL });
}

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({
      id: 'send-link', title: 'Send to Shizzle', contexts: ['link'],
      targetUrlPatterns: ['*://*.youtube.com/*', '*://youtu.be/*'],
    });
    chrome.contextMenus.create({
      id: 'send-page', title: 'Send to Shizzle', contexts: ['page', 'video'],
      documentUrlPatterns: ['*://*.youtube.com/*', '*://youtu.be/*'],
    });
  });
});

chrome.action.onClicked.addListener(tab => { void sendToShizzle(tab.url); });
chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (info.menuItemId === 'send-link') void sendToShizzle(info.linkUrl);
  else if (info.menuItemId === 'send-page') void sendToShizzle(info.pageUrl || tab?.url);
});
