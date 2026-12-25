pub mod error;
pub mod ffi;
pub mod fingerprint;
pub mod models;
pub mod obsidian;
pub mod storage;

pub use error::{RoseError, RoseResult};
pub use fingerprint::{compute_doc_fingerprint, DocFingerprint};
pub use models::{
    AnnotationKind, AnnotationRecord, DocKind, DocumentRecord, InkPoint, InkStroke, InkTool,
    NormalizedRect, PaperPreset, RoseDeepLink, SemanticColor,
};
pub use obsidian::{merge_into_obsidian_note, render_obsidian_managed_block};
pub use storage::RoseStore;
