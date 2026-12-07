const HOST = 'com.bestdownloadmanager.host';
const pending = new Set();
async function notify(title, message) { try { await chrome.notifications.create({type:'basic',iconUrl:'icon.png',title,message}); } catch (_) {} }
async function forwardDownload(item) {
  if (!item || !/^https?:/i.test(item.url || '') || pending.has(item.id)) return;
  const {enabled=true}=await chrome.storage.local.get({enabled:true}); if(!enabled)return;
  pending.add(item.id);
  try { const reply=await chrome.runtime.sendNativeMessage(HOST,{type:'download',url:item.url,filename:item.filename||''}); if(!reply||reply.accepted!==true)throw new Error(reply?.error||'Native host did not accept the download'); await chrome.downloads.cancel(item.id); await notify('Download sent','The file is now handled by Best Download Manager.'); }
  catch(error){await notify('Best Download Manager unavailable',String(error.message||error));} finally{pending.delete(item.id);}
}
chrome.downloads.onCreated.addListener(item=>{void forwardDownload(item);});
chrome.runtime.onMessage.addListener((message,sender,sendResponse)=>{
  if(message?.type!=='videoDownload')return false;
  const pageUrl=String(message.pageUrl||'');const mediaUrl=String(message.mediaUrl||'');const quality=String(message.quality||'best');
  if(!/^https?:\/\//i.test(pageUrl)){sendResponse({accepted:false,error:'Unsupported page URL'});return false;}
  chrome.runtime.sendNativeMessage(HOST,{type:'video_download',url:pageUrl,media_url:mediaUrl,quality},reply=>{
    if(chrome.runtime.lastError)sendResponse({accepted:false,error:chrome.runtime.lastError.message});
    else sendResponse(reply||{accepted:false,error:'No response from desktop bridge'});
  });
  return true;
});
chrome.runtime.onInstalled.addListener(()=>{chrome.storage.local.get({enabled:true}).then(value=>chrome.storage.local.set(value));});
