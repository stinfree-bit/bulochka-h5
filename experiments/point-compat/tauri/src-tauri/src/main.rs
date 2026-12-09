use pd_equity::EqResult;
use point_core_probe::{Request, Vpip};

#[tauri::command]
async fn equity(request: Request) -> Result<EqResult, String> {
    tauri::async_runtime::spawn_blocking(move || point_core_probe::equity(request))
        .await
        .map_err(|error| error.to_string())?
}

#[tauri::command]
async fn stats() -> Result<Vpip, String> {
    tauri::async_runtime::spawn_blocking(|| {
        point_core_probe::stats().map_err(|error| error.to_string())
    })
    .await
    .map_err(|error| error.to_string())?
}

#[tauri::command]
fn receipt(text: String) -> Result<(), String> {
    if let Some(path) = std::env::var_os("POINT_PROBE_RECEIPT") {
        std::fs::write(path, text).map_err(|error| error.to_string())?;
    }
    Ok(())
}

fn main() {
    tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![equity, stats, receipt])
        .run(tauri::generate_context!())
        .expect("Tauri application failed");
}
