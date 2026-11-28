const form = document.querySelector('#add');
const input = document.querySelector('#url');
const message = document.querySelector('#message');
const queue = document.querySelector('#queue');
let queueSnapshot = '';
const errors = {
  YOUTUBE_SIGN_IN_REQUIRED: 'YouTube requested a sign-in. This download needs a local cookie connection.',
  VIDEO_UNAVAILABLE: 'This video is unavailable. Check the link or try another video.',
  SOURCE_SIZE: 'This video exceeds the 2 GB source limit.',
  LIVE_VIDEO: 'Wait until this livestream has finished, then retry the download.',
  SOURCE_INVALID: 'The downloaded file did not pass the MP4 check.',
  DOWNLOAD_FAILED: 'The download did not finish. You can retry it.',
};

async function request(path, data) {
  const options = data === undefined ? {} : {
    method: 'POST', headers: { 'Content-Type': 'application/json', 'X-Shizzle-Client': 'local-queue' },
    body: JSON.stringify(data),
  };
  const response = await fetch(path, options);
  const result = await response.json();
  if (!response.ok) throw new Error(result.detail || 'The request could not be completed.');
  return result;
}

function text(tag, value, className) {
  const element = document.createElement(tag);
  element.textContent = value;
  if (className) element.className = className;
  return element;
}

async function refresh() {
  try {
    const { acquisitions } = await request('/api/acquisitions');
    document.querySelector('#connection').textContent = 'Mac connected';
    const snapshot = JSON.stringify(acquisitions);
    if (snapshot === queueSnapshot) return;
    queueSnapshot = snapshot;
    document.querySelector('#count').textContent = `${acquisitions.length} ${acquisitions.length === 1 ? 'track' : 'tracks'}`;
    queue.replaceChildren();
    if (!acquisitions.length) queue.append(text('p', 'Your next practice track starts with a link.', 'empty'));
    for (const item of acquisitions) {
      const row = text('article', '', `track ${item.state}`);
      const detail = text('div', '');
      detail.append(text('h3', item.metadata.title || `YouTube · ${item.video_id}`));
      if (item.metadata.artist) detail.append(text('p', item.metadata.artist, 'meta'));
      let state = 'Queued for this Mac';
      if (item.state === 'downloading') state = `Downloading · ${Math.round(item.progress)}%`;
      if (item.state === 'downloaded') state = `Downloaded on this Mac · ${(item.metadata.bytes / 1024 / 1024).toFixed(1)} MB · Not yet in S3`;
      if (item.state === 'failed') state = errors[item.error_code] || errors.DOWNLOAD_FAILED;
      detail.append(text('div', state, 'state'));
      if (item.state === 'downloading') {
        const progress = document.createElement('progress');
        progress.max = 100; progress.value = item.progress; detail.append(progress);
      }
      row.append(detail);
      const actions = text('div', '', 'actions');
      if (item.state === 'downloaded') {
        const link = text('a', 'Save MP4', 'download-link');
        link.href = `/api/acquisitions/${item.id}/source`;
        actions.append(link);
      }
      if (item.state === 'failed') {
        const retry = text('button', 'Retry', 'secondary');
        retry.onclick = async () => {
          retry.disabled = true;
          try { await request(`/api/acquisitions/${item.id}/retry`, {}); await refresh(); }
          catch (error) { message.textContent = error.message; }
        };
        actions.append(retry);
      }
      row.append(actions); queue.append(row);
    }
  } catch {
    document.querySelector('#connection').textContent = 'Mac disconnected';
    message.textContent = 'Start the Shizzle downloader in Docker, then refresh this page.';
  }
}

async function submit(url) {
  const button = form.querySelector('button');
  button.disabled = true;
  try {
    const item = await request('/api/acquisitions', { url });
    message.textContent = item.state === 'downloaded' ? 'This video is already downloaded.' : 'Saved to your download queue.';
    input.value = '';
    await refresh();
  } catch (error) { message.textContent = error.message; }
  finally { button.disabled = false; }
}
form.addEventListener('submit', event => { event.preventDefault(); void submit(input.value); });

async function receiveLink() {
  const params = new URLSearchParams(location.hash.slice(1));
  const link = params.get('add');
  if (link) {
    history.replaceState(null, '', location.pathname);
    input.value = link;
    message.textContent = 'Link received. Choose Download to start.';
  }
}
window.addEventListener('hashchange', receiveLink);
void refresh();
void receiveLink();
setInterval(refresh, 2000);
