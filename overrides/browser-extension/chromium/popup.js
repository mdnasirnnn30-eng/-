const toggle = document.getElementById('enabled');
const status = document.getElementById('status');
chrome.storage.local.get({ enabled: true }).then(v => { toggle.checked = v.enabled; });
toggle.addEventListener('change', () => chrome.storage.local.set({ enabled: toggle.checked }));
chrome.runtime.sendNativeMessage('com.bestdownloadmanager.host', { type: 'ping' }, reply => {
  status.textContent = chrome.runtime.lastError ? 'Desktop bridge not registered. Run Register-Browser-Integration.ps1.' : (reply?.ok ? 'Desktop bridge connected.' : 'Desktop bridge did not respond.');
});