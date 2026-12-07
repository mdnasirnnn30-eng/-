(() => {
  if (window.__bdmVideoOverlayInstalled) return;
  window.__bdmVideoOverlayInstalled = true;
  const attached = new WeakSet();
  const qualities = [["Best quality","best"],["4K (2160p)","2160"],["1440p","1440"],["1080p","1080"],["720p","720"],["480p","480"],["360p","360"]];
  function attach(video) {
    if (!(video instanceof HTMLVideoElement) || attached.has(video)) return;
    attached.add(video);
    const host=document.createElement("div");host.style.cssText="position:absolute;z-index:2147483646;top:12px;right:12px";
    const shadow=host.attachShadow({mode:"closed"});
    const style=document.createElement("style");
    style.textContent=`:host{all:initial}button{font:600 13px Arial;border:0;border-radius:7px;padding:9px 11px;color:#fff;background:#1769e0;cursor:pointer;box-shadow:0 2px 9px #0008}.panel{display:none;margin-top:6px;padding:8px;background:#172235;border-radius:9px;box-shadow:0 4px 18px #0009}.panel.open{display:grid;gap:6px}.panel button{width:100%;text-align:left;background:#263a56}.status{font:12px Arial;color:white;margin-top:5px;max-width:180px}`;
    const button=document.createElement("button");button.textContent="⬇ Download";button.type="button";
    const panel=document.createElement("div");panel.className="panel";const status=document.createElement("div");status.className="status";status.setAttribute("role","status");
    for(const [label,quality] of qualities){const option=document.createElement("button");option.type="button";option.textContent=label;option.addEventListener("click",()=>{status.textContent="Sending to Best Download Manager…";chrome.runtime.sendMessage({type:"videoDownload",pageUrl:location.href,mediaUrl:video.currentSrc||video.src||"",quality},reply=>{if(chrome.runtime.lastError)status.textContent="Desktop connection unavailable";else status.textContent=reply?.accepted?"Download request sent":(reply?.error||"Could not start download")})});panel.append(option)}
    button.addEventListener("click",()=>panel.classList.toggle("open"));shadow.append(style,button,panel,status);
    const parent=video.parentElement;if(!parent)return;if(getComputedStyle(parent).position==="static")parent.style.position="relative";parent.append(host);
    video.addEventListener("emptied",()=>host.remove(),{once:true});
  }
  const scan=root=>{if(root instanceof HTMLVideoElement)attach(root);if(root.querySelectorAll)root.querySelectorAll("video").forEach(attach)};
  scan(document);new MutationObserver(records=>records.forEach(r=>r.addedNodes.forEach(scan))).observe(document.documentElement,{childList:true,subtree:true});
})();