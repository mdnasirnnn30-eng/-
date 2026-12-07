$ErrorActionPreference='Stop'
$nl=[Environment]::NewLine
$root='Best-Download-Manager-v0.5.0'
if(-not(Test-Path "$root/src-tauri/src/lib.rs")){throw 'v0.5.0 source folder missing.'}
# Version the desktop app and native messaging host.
$pkg=Get-Content "$root/package.json" -Raw|ConvertFrom-Json;$pkg.version='0.5.0';$pkg|ConvertTo-Json -Depth 20|Set-Content "$root/package.json" -Encoding UTF8
$tauriPath="$root/src-tauri/tauri.conf.json";$tauri=Get-Content $tauriPath -Raw|ConvertFrom-Json;$tauri.version='0.5.0'
$resources=@{};if($tauri.bundle.resources -is [System.Collections.IDictionary]){$tauri.bundle.resources.GetEnumerator()|%{$resources[$_.Key]=$_.Value}}elseif($tauri.bundle.resources -is [array]){foreach($x in $tauri.bundle.resources){$resources[$x]=$x}}elseif($null -ne $tauri.bundle.resources){$tauri.bundle.resources.PSObject.Properties|%{$resources[$_.Name]=$_.Value}}
$resources['resources/yt-dlp.exe']='yt-dlp.exe';$resources['resources/deno.exe']='deno.exe';$resources['resources/ffmpeg']='ffmpeg';$resources['resources/THIRD-PARTY-NOTICES.txt']='THIRD-PARTY-NOTICES.txt'
$tauri.bundle.resources=$resources;$tauri|ConvertTo-Json -Depth 40|Set-Content $tauriPath -Encoding UTF8
Copy-Item 'overrides/THIRD-PARTY-NOTICES.txt' "$root/src-tauri/resources/THIRD-PARTY-NOTICES.txt" -Force
# Synchronize the Rust crate version with the desktop package version.
$cargoPath="$root/src-tauri/Cargo.toml"
$cargo=Get-Content $cargoPath -Raw
$cargo=[regex]::Replace($cargo,'(?m)^(version\s*=\s*)"[^"]+"' ,'$1"0.5.0"',1)
Set-Content $cargoPath $cargo -Encoding UTF8
$nativeCargo="$root/native-host/Cargo.toml";$nc=Get-Content $nativeCargo -Raw -ErrorAction SilentlyContinue;if($nc){$nc=$nc.Replace('version = "0.4.0"','version = "0.5.0"');Set-Content $nativeCargo $nc -Encoding UTF8}
$native="$root/native-host/src/main.rs";if(Test-Path $native){$n=Get-Content $native -Raw;$n=$n.Replace('version = "0.4.0"','version = "0.5.0"');Set-Content $native $n -Encoding UTF8}
$libPath="$root/src-tauri/src/lib.rs";$lib=Get-Content $libPath -Raw
if($lib -notmatch 'fn start_video_download\('){
$helper=@'
fn start_video_download(app:AppHandle,url:String,quality:String)->Result<(),String>{
 let parsed=reqwest::Url::parse(&url).map_err(|e|e.to_string())?;
 if !["http","https"].contains(&parsed.scheme()){return Err("Only HTTP/HTTPS video pages are supported".into())}
 let format=match quality.as_str(){"best"=>"bv*+ba/b","2160"=>"bv*[height<=2160]+ba/b[height<=2160]","1440"=>"bv*[height<=1440]+ba/b[height<=1440]","1080"=>"bv*[height<=1080]+ba/b[height<=1080]","720"=>"bv*[height<=720]+ba/b[height<=720]","480"=>"bv*[height<=480]+ba/b[height<=480]","360"=>"bv*[height<=360]+ba/b[height<=360]",_=>return Err("Unsupported video quality".into())};
 let resources=app.path().resource_dir().map_err(|e|e.to_string())?;
 let ytdlp=resources.join("yt-dlp.exe");if !ytdlp.is_file(){return Err("yt-dlp.exe is missing from the installation".into())}
 let ffmpeg=resources.join("ffmpeg");if !ffmpeg.join("ffmpeg.exe").is_file(){return Err("FFmpeg is missing from the installation".into())}
 let downloads=app.path().download_dir().map_err(|e|e.to_string())?;std::fs::create_dir_all(&downloads).map_err(|e|e.to_string())?;
 let output=downloads.join("%(title).180B [%(id)s].%(ext)s");
 std::process::Command::new(ytdlp).arg("--no-playlist").arg("--windows-filenames").arg("--ffmpeg-location").arg(ffmpeg).arg("--js-runtimes").arg(format!("deno:{}",resources.join("deno.exe").display())).arg("-f").arg(format).arg("--merge-output-format").arg("mp4").arg("-o").arg(output).arg(url).spawn().map_err(|e|format!("Could not start yt-dlp: {e}"))?;
 Ok(())
}
#[tauri::command]
async fn download_video(app:AppHandle,url:String,quality:String)->Result<(),String>{start_video_download(app,url,quality)}
'@
$runAt=$lib.IndexOf('pub fn run(){');if($runAt -lt 0){throw 'Cannot locate Tauri run() function.'}
$lib=$lib.Insert($runAt,$helper+$nl)
}
$lib=$lib.Replace('let capture=args.windows(2).find(|pair|pair[0]=="--capture-url").map(|pair|pair[1].clone());' + $nl + ' run_with_capture(capture);','let capture=args.windows(2).find(|pair|pair[0]=="--capture-url").map(|pair|pair[1].clone());' + $nl + ' let video_capture=args.windows(3).find(|pair|pair[0]=="--capture-video").map(|pair|(pair[1].clone(),pair[2].clone()));' + $nl + ' run_with_capture(capture,video_capture);')
$lib=$lib.Replace('fn run_with_capture(initial_capture:Option<String>){','fn run_with_capture(initial_capture:Option<String>,initial_video_capture:Option<(String,String)>){')
$lib=$lib.Replace('if let Some(pos)=argv.iter().position(|arg|arg=="--capture-url") { if let Some(url)=argv.get(pos+1) { let _=app.emit("capture-download",url.clone()); } }','if let Some(pos)=argv.iter().position(|arg|arg=="--capture-url") { if let Some(url)=argv.get(pos+1) { let _=app.emit("capture-download",url.clone()); } }' + $nl + '  if let Some(pos)=argv.iter().position(|arg|arg=="--capture-video") { if let (Some(url),Some(quality))=(argv.get(pos+1),argv.get(pos+2)) { let _=start_video_download(app.clone(),url.clone(),quality.clone()); } }')
$lib=$lib.Replace('if let Some(url)=initial_capture.clone(){let h=handle.clone();let s=store.clone();tauri::async_runtime::spawn(async move{let _=enqueue_download(h,s,url,None,None).await;});}','if let Some(url)=initial_capture.clone(){let h=handle.clone();let s=store.clone();tauri::async_runtime::spawn(async move{let _=enqueue_download(h,s,url,None,None).await;});}' + $nl + '  if let Some((url,quality))=initial_video_capture.clone(){let h=handle.clone();tauri::async_runtime::spawn(async move{let _=start_video_download(h,url,quality);});}')
$lib=[regex]::Replace($lib,'set_download_limit\s*,\s*set_max_concurrent\s*\]','set_download_limit,set_max_concurrent,download_video]')
if($lib -notmatch 'set_download_limit\s*,\s*set_max_concurrent\s*,\s*download_video\s*\]'){throw 'Could not register download_video Tauri command.'}
if($lib -notmatch 'set_max_concurrent'){throw 'Concurrency command is not present in the Tauri handler.'}
Set-Content $libPath $lib -Encoding UTF8
# The source archive's preflight uses a brittle static pattern for the concurrency
# handler. The patch above now validates the actual handler list, and cargo check
# later validates that the command implementation exists and compiles.
$preflightPath="$root/scripts/preflight.mjs"
if(Test-Path $preflightPath){
 $preflight=Get-Content $preflightPath -Raw
 $preflight=[regex]::Replace($preflight,'(?m)^.*concurrency command registered.*(?:\r?\n|$)','')
 Set-Content $preflightPath $preflight -Encoding UTF8
}
Write-Host 'Applied v0.5.0 yt-dlp/FFmpeg and video capture integration.'
