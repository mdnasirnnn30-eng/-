$ErrorActionPreference = 'Stop'
$nl = [Environment]::NewLine
$crlf = [string][char]13 + [char]10
$root = 'Best-Download-Manager-v0.4.0'
if (-not (Test-Path "$root/package.json")) { throw 'v0.4.0 source folder missing.' }
$pkgPath = "$root/package.json"
$pkg = Get-Content $pkgPath -Raw | ConvertFrom-Json
$pkg.version = '0.4.0'
$pkg | ConvertTo-Json -Depth 20 | Set-Content $pkgPath -Encoding UTF8
$cargoPath = "$root/src-tauri/Cargo.toml"
$cargo = Get-Content $cargoPath -Raw
$cargo = $cargo.Replace('version = "0.3.9"', 'version = "0.4.0"')
if ($cargo -notmatch 'tauri-plugin-single-instance') { $cargo = $cargo.Replace('tauri-plugin-dialog = "2"', ('tauri-plugin-dialog = "2"' + $nl + 'tauri-plugin-single-instance = "2"')) }
Set-Content $cargoPath $cargo -Encoding UTF8
$tauriPath = "$root/src-tauri/tauri.conf.json"
$tauri = Get-Content $tauriPath -Raw | ConvertFrom-Json
$tauri.version = '0.4.0'
$tauri.bundle | Add-Member -NotePropertyName resources -NotePropertyValue @{
  'resources/bdm-native-host.exe' = 'bdm-native-host.exe'
  '../browser-extension/chromium' = 'browser-extension/chromium'
  '../browser-extension/firefox' = 'browser-extension/firefox'
  '../scripts/Register-Browser-Integration.ps1' = 'Register-Browser-Integration.ps1'
} -Force
$tauri | ConvertTo-Json -Depth 30 | Set-Content $tauriPath -Encoding UTF8
$libPath = "$root/src-tauri/src/lib.rs"
$lib = Get-Content $libPath -Raw
$lib = $lib.Replace('use tokio::{fs::{self, File, OpenOptions}, io::AsyncWriteExt, task::JoinHandle};', ('use tokio::{fs::{self, File, OpenOptions}, io::AsyncWriteExt};' + $nl + 'use tauri::async_runtime::JoinHandle;'))
$lib = $lib.Replace(' && e.task.as_ref().map(|t| t.is_finished()).unwrap_or(true)', '')
$lib = $lib.Replace('if e.task.as_ref().map(|t|!t.is_finished()).unwrap_or(false){return Err("Download task is already running".into())}', '')
$addFn = $lib.IndexOf('async fn add_download(')
$addStart = if ($addFn -ge 0) { $lib.LastIndexOf('#[tauri::command]', $addFn) } else { -1 }
$nowStart = $lib.IndexOf('fn now_ms()')
if ($addStart -lt 0 -or $addFn -lt 0 -or $nowStart -lt 0) { throw 'Cannot locate add_download replacement range.' }
$newAdd = @'
async fn enqueue_download(app:AppHandle,state:Shared,url:String,directory:Option<String>,scheduled_at:Option<u64>)->Result<String,String>{
 let parsed=reqwest::Url::parse(&url).map_err(|e|e.to_string())?;if !["http","https"].contains(&parsed.scheme()){return Err("Only HTTP and HTTPS URLs are supported".into())}
 let dir=directory.map(PathBuf::from).or_else(||app.path().download_dir().ok()).ok_or("Cannot find Downloads folder")?;fs::create_dir_all(&dir).await.map_err(|e|e.to_string())?;
 let filename=safe_name(&url);let path=unique_download_path(&dir,&filename,&state);
 let id=Uuid::new_v4().to_string();let view=DownloadView{id:id.clone(),url:url.clone(),filename:path.file_name().unwrap().to_string_lossy().into(),status:if scheduled_at.map(|t|t>now_ms()).unwrap_or(false){"Scheduled"}else{"Queued"}.into(),downloaded:0,total:None,speed:0,path:path.to_string_lossy().into(),scheduled_at};
 {let mut g=state.lock().map_err(|_|"Download state is unavailable")?;let order=g.next_queue_order;g.next_queue_order+=1;g.entries.insert(id.clone(),Entry{view,task:None,cancel:false,queue_order:order});}persist(&state);schedule_queued(app,state.clone());Ok(id)
}
#[tauri::command]
async fn add_download(app:AppHandle,state:State<'_,Shared>,url:String,directory:Option<String>,scheduled_at:Option<u64>)->Result<String,String>{
 enqueue_download(app,state.inner().clone(),url,directory,scheduled_at).await
}
'@
$lib = $lib.Substring(0,$addStart) + $newAdd + $lib.Substring($nowStart)
$runStart = $lib.IndexOf('pub fn run(){')
$testStart = $lib.IndexOf('#[cfg(test)]', $runStart)
if ($runStart -lt 0 -or $testStart -lt 0) { throw 'Cannot locate run() replacement range.' }
$newRun = @'
pub fn run(){
 let args:Vec<String>=std::env::args().collect();
 let capture=args.windows(2).find(|pair|pair[0]=="--capture-url").map(|pair|pair[1].clone());
 run_with_capture(capture);
}
fn run_with_capture(initial_capture:Option<String>){
 let data_dir=std::env::temp_dir().join("best-download-manager");
 let store_path=std::env::var_os("APPDATA").map(PathBuf::from).unwrap_or_else(||data_dir.clone()).join("BestDownloadManager").join("downloads.json");
 if let Some(parent)=store_path.parent(){let _=std::fs::create_dir_all(parent);}
 let mut entries=HashMap::new();if let Ok(bytes)=std::fs::read(&store_path){if let Ok(views)=serde_json::from_slice::<Vec<DownloadView>>(&bytes){for mut v in views{if ["Downloading","Queued","Starting"].contains(&v.status.as_str()){v.status="Paused".into();v.speed=0;}let order=entries.len() as u64+1;entries.insert(v.id.clone(),Entry{view:v,task:None,cancel:false,queue_order:order});}}}
 let store:Shared=Arc::new(Mutex::new(Store{next_queue_order:entries.len() as u64+1,entries,data_file:store_path,limit_bps:0,max_concurrent:3}));
 tauri::Builder::default().plugin(tauri_plugin_dialog::init())
 .plugin(tauri_plugin_single_instance::init(|app,argv,_cwd|{
  if let Some(pos)=argv.iter().position(|arg|arg=="--capture-url") { if let Some(url)=argv.get(pos+1) { let _=app.emit("capture-download",url.clone()); } }
  if let Some(window)=app.get_webview_window("main"){let _=window.set_focus();}
 }))
 .manage(store)
 .setup(move |app| {
  let handle=app.handle().clone();
  let store=app.state::<Shared>().inner().clone();
  if let Some(url)=initial_capture.clone(){let h=handle.clone();let s=store.clone();tauri::async_runtime::spawn(async move{let _=enqueue_download(h,s,url,None,None).await;});}
  tauri::async_runtime::spawn(async move { loop { schedule_queued(handle.clone(),store.clone()); tokio::time::sleep(Duration::from_secs(1)).await; } });
  Ok(())
 })
 .invoke_handler(tauri::generate_handler![list_downloads,add_download,pause_download,resume_download,cancel_download,remove_download,set_download_limit,set_max_concurrent])
 .run(tauri::generate_context!()).expect("error while running Best Download Manager");
}
'@
$lib = $lib.Substring(0,$runStart) + $newRun + $lib.Substring($testStart)
Set-Content $libPath $lib -Encoding UTF8
$appPath = "$root/src/App.tsx"
$app = Get-Content $appPath -Raw
if (-not $app.Contains("import { listen } from '@tauri-apps/api/event';")) { $app = $app.Replace("import { invoke } from '@tauri-apps/api/core';", ("import { invoke } from '@tauri-apps/api/core';" + $nl + "import { listen } from '@tauri-apps/api/event';")) }
$oldEffect = " useEffect(()=>{refresh();const t=setInterval(refresh,1200);return()=>clearInterval(t)},[]);"
$newEffect = " useEffect(()=>{refresh();const t=setInterval(refresh,1200);let unlisten:(()=>void)|undefined;let disposed=false;listen<string>('capture-download',async(event)=>{const captured=event.payload;if(!/^https?:\/\//i.test(captured))return;try{await invoke('add_download',{url:captured,directory:null,scheduledAt:null});setNotice('Browser download sent to Best Download Manager');refresh()}catch(e){setNotice(String(e))}}).then(fn=>{if(disposed)fn();else unlisten=fn});return()=>{disposed=true;clearInterval(t);unlisten?.()}},[]);"
if ($app.Contains($oldEffect)) { $app = $app.Replace($oldEffect,$newEffect) } elseif (-not $app.Contains("listen<string>('capture-download'")) { throw 'Could not patch App.tsx browser event listener.' }
$app = $app.Replace('v0.3.9','v0.4.0')
Set-Content $appPath $app -Encoding UTF8
New-Item -ItemType Directory -Path "$root/src-tauri/src" -Force | Out-Null
New-Item -ItemType Directory -Path "$root/native-host/src" -Force | Out-Null
Copy-Item 'overrides/native-host/Cargo.toml' "$root/native-host/Cargo.toml" -Force
Copy-Item 'overrides/src-tauri/src/native_host.rs' "$root/native-host/src/main.rs" -Force
New-Item -ItemType Directory -Path "$root/src-tauri/resources" -Force | Out-Null
Copy-Item 'overrides/browser-extension' "$root/browser-extension" -Recurse -Force
Copy-Item 'overrides/scripts/Register-Browser-Integration.ps1' "$root/scripts/Register-Browser-Integration.ps1" -Force
Copy-Item "$root/src-tauri/icons/icon.png" "$root/browser-extension/chromium/icon.png" -Force
Copy-Item "$root/src-tauri/icons/icon.png" "$root/browser-extension/firefox/icon.png" -Force
Write-Host 'Applied v0.4.0 browser integration source overlay.'
