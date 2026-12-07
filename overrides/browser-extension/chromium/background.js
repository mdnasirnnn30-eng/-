const HOST = 'com.bestdownloadmanager.host';
const pending = new Set();
async function notify(title, message) {
  try { await chrome.notifications.create({ type: 'basic', iconUrl: 'icon.png', title, message }); } catch (_) {}
}
async function forwardDownload(item) {
  if (!item || !/^https?:/i.test(item.url || '') || pending.has(item.id)) return;
  const { enabled = true } = await chrome.storage.local.get({ enabled: true });
  if (!enabled) return;
  pending.add(item.id);
  try {
    const reply = await chrome.runtime.sendNativeMessage(HOST, { type: 'download', url: item.url, filename: item.filename || '' });
    if (!reply || reply.accepted !== true) throw new Error(reply?.error || 'Native host did not accept the download');
    await chrome.downloads.cancel(item.id);
    await notify('Download sent', 'The file is now handled by Best Download Manager.');
  } catch (error) {
    await notify('Best Download Manager unavailable', String(error.message || error));
  } finally { pending.delete(item.id); }
}
chrome.downloads.onCreated.addListener(item => { void forwardDownload(item); });
chrome.runtime.onInstalled.addListener(() => {
  chrome.storage.local.get({ enabled: true }).then(value => chrome.storage.local.set(value));
});