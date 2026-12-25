use thiserror::Error;

#[derive(Debug, Error)]
pub enum RoseError {
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),

    #[error("SQLite error: {0}")]
    Db(#[from] rusqlite::Error),

    #[error("JSON serialization error: {0}")]
    Json(#[from] serde_json::Error),

    #[error("Invalid deep link URI: {0}")]
    InvalidUri(String),
}

pub type RoseResult<T> = Result<T, RoseError>;
