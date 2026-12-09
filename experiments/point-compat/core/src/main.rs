use std::io;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    if std::env::args().nth(1).as_deref() == Some("--stats") {
        println!("{}", serde_json::to_string(&point_core_probe::stats()?)?);
    } else {
        let request = serde_json::from_reader(io::stdin().lock())?;
        let result = point_core_probe::equity(request)?;
        println!("{}", serde_json::to_string(&result)?);
    }
    Ok(())
}
