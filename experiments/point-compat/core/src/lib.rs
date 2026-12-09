use pd_equity::{EqResult, equity_exact_hu};
use pd_model::{Card, Room, canonicalize_and_verify};
use pd_stats::{QueryFilter, StatEngine, Subject, canonical_pack};
use pd_storage::Database;
use serde::{Deserialize, Serialize};

#[derive(Deserialize)]
pub struct Request {
    pub hero: [String; 2],
    pub villain: [String; 2],
}

pub fn equity(request: Request) -> Result<EqResult, String> {
    fn parse(card: &str) -> Result<Card, String> {
        Card::parse(card).ok_or_else(|| format!("Invalid card {card}"))
    }

    equity_exact_hu(
        [parse(&request.hero[0])?, parse(&request.hero[1])?],
        [parse(&request.villain[0])?, parse(&request.villain[1])?],
        &[],
    )
    .map_err(|error| error.to_string())
}

#[derive(Serialize)]
pub struct Vpip {
    pub actions: u64,
    pub opportunities: u64,
    pub value: Option<f64>,
}

// Synthetic hand. Alpha folds the small blind and has zero voluntary investments.
const HAND: &str =
    "PokerStars Hand #9001: Hold'em No Limit ($0.50/$1.00 USD) - 2026/12/01 10:00:00 UTC
Table 'T1' 6-max Seat #1 is the button
Seat 1: Alpha ($100.00 in chips)
Seat 2: Bravo ($100.00 in chips)
Alpha: posts small blind $0.50
Bravo: posts big blind $1.00
*** HOLE CARDS ***
Dealt to Alpha [As Kd]
Alpha: folds
Uncalled bet ($0.50) returned to Bravo
Bravo collected $1.00 from pot
*** SUMMARY ***
Total pot $1.00 | Rake $0
";

pub fn stats() -> Result<Vpip, Box<dyn std::error::Error>> {
    let dir = tempfile::tempdir()?;
    let raw = pd_parsers::parse_hand_auto(HAND).map_err(|error| format!("{error:?}"))?;
    let hand = canonicalize_and_verify(raw, 1, 1).map_err(|error| format!("{error:?}"))?;
    let mut db = Database::open_or_create(dir.path())?;
    db.ingest_hands("point-probe", vec![hand], vec![])?;
    let alpha = db
        .resolve_player_id(Room::PokerStars, "Alpha")?
        .ok_or("Missing synthetic player Alpha")?;
    let result = StatEngine::compute(
        &db,
        &canonical_pack(),
        &Subject::player(alpha),
        &QueryFilter::new(),
        &["VPIP"],
    )?;
    let vpip = result.get("VPIP").ok_or("Missing VPIP result")?;

    Ok(Vpip {
        actions: vpip.actions,
        opportunities: vpip.opps,
        value: vpip.value,
    })
}
