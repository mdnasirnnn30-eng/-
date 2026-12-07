use serde_json::{json, Value};
use std::io::{self, Read, Write};
use std::path::PathBuf;
use std::process::Command;
fn read_message(input:&mut impl Read)->io::Result<Option<Value>>{
 let mut header=[0u8;4];let mut first=[0u8;1];match input.read(&mut first)?{0=>return Ok(None),_=>header[0]=first[0]}
 input.read_exact(&mut header[1..])?;let len=u32::from_le_bytes(header) as usize;
 if len==0||len>1024*1024{return Err(io::Error::new(io::ErrorKind::InvalidData,"Invalid native message length"))}
 let mut body=vec![0u8;len];input.read_exact(&mut body)?;serde_json::from_slice(&body).map(Some).map_err(|e|io::Error::new(io::ErrorKind::InvalidData,e))
}
fn write_message(output:&mut impl Write,value:&Value)->io::Result<()>{let body=serde_json::to_vec(value)?;output.write_all(&(body.len() as u32).to_le_bytes())?;output.write_all(&body)?;output.flush()}
fn desktop_exe()->io::Result<PathBuf>{
 let host=std::env::current_exe()?;let install_dir=host.parent().and_then(|p|p.parent()).ok_or_else(||io::Error::new(io::ErrorKind::NotFound,"Cannot locate installation directory"))?;
 for name in ["best-download-manager.exe","Best Download Manager.exe"]{let candidate=install_dir.join(name);if candidate.is_file(){return Ok(candidate)}}
 Err(io::Error::new(io::ErrorKind::NotFound,"Best Download Manager executable was not found beside resources"))
}
fn handle(message:Value)->Value{
 match message.get("type").and_then(Value::as_str).unwrap_or(""){
  "ping"=>json!({"ok":true,"version":env!("CARGO_PKG_VERSION")}),
  "download"=>{
   let url=message.get("url").and_then(Value::as_str).unwrap_or("");let parsed=match reqwest::Url::parse(url){Ok(v)=>v,Err(_)=>return json!({"accepted":false,"error":"Invalid URL"})};
   if !["http","https"].contains(&parsed.scheme()){return json!({"accepted":false,"error":"Only HTTP and HTTPS downloads are supported"})}
   let exe=match desktop_exe(){Ok(v)=>v,Err(e)=>return json!({"accepted":false,"error":e.to_string()})};
   match Command::new(exe).arg("--capture-url").arg(url).spawn(){Ok(_)=>json!({"accepted":true}),Err(e)=>json!({"accepted":false,"error":format!("Could not start desktop app: {e}")})}
  },
  "video_download"=>{
   let url=message.get("url").and_then(Value::as_str).unwrap_or("");let parsed=match reqwest::Url::parse(url){Ok(v)=>v,Err(_)=>return json!({"accepted":false,"error":"Invalid video page URL"})};
   if !["http","https"].contains(&parsed.scheme()){return json!({"accepted":false,"error":"Only HTTP and HTTPS video pages are supported"})}
   let quality=message.get("quality").and_then(Value::as_str).unwrap_or("best");
   if !["best","2160","1440","1080","720","480","360"].contains(&quality){return json!({"accepted":false,"error":"Unsupported video quality"})}
   let host_dir=match std::env::current_exe().ok().and_then(|p|p.parent().map(|x|x.to_path_buf())){Some(v)=>v,None=>return json!({"accepted":false,"error":"Cannot locate installed video tools"})};
   if !host_dir.join("yt-dlp.exe").is_file() || !host_dir.join("deno.exe").is_file() || !host_dir.join("ffmpeg").join("ffmpeg.exe").is_file(){return json!({"accepted":false,"error":"Video tools are missing. Repair or reinstall Best Download Manager."})}
   let exe=match desktop_exe(){Ok(v)=>v,Err(e)=>return json!({"accepted":false,"error":e.to_string()})};
   match Command::new(exe).arg("--capture-video").arg(url).arg(quality).spawn(){Ok(_)=>json!({"accepted":true}),Err(e)=>json!({"accepted":false,"error":format!("Could not start desktop app: {e}")})}
  },
  _=>json!({"ok":false,"error":"Unsupported message"})
 }
}
fn main()->io::Result<()>{let stdin=io::stdin();let stdout=io::stdout();let mut input=stdin.lock();let mut output=stdout.lock();while let Some(message)=read_message(&mut input)?{write_message(&mut output,&handle(message))?;}Ok(())}
