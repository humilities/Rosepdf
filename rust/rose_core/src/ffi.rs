use std::ffi::{CStr, CString};
use std::os::raw::c_char;

use serde::Serialize;

use crate::fingerprint::compute_doc_fingerprint;
use crate::models::{AnnotationRecord, DocumentRecord, InkStroke, RoseDeepLink};
use crate::obsidian::merge_into_obsidian_note;
use crate::storage::RoseStore;

#[derive(Serialize)]
struct FfiEnvelope<T: Serialize> {
    ok: bool,
    data: Option<T>,
    error: Option<String>,
}

fn to_c_json<T: Serialize>(res: Result<T, String>) -> *mut c_char {
    let envelope = match res {
        Ok(data) => FfiEnvelope {
            ok: true,
            data: Some(data),
            error: None,
        },
        Err(err) => FfiEnvelope {
            ok: false,
            data: None,
            error: Some(err),
        },
    };
    let json = serde_json::to_string(&envelope)
        .unwrap_or_else(|_| "{\"ok\":false,\"error\":\"serialization failure\"}".to_string());
    CString::new(json)
        .unwrap_or_else(|_| CString::new("{\"ok\":false,\"error\":\"nul byte\"}").unwrap())
        .into_raw()
}

unsafe fn read_c_str(ptr: *const c_char) -> Result<String, String> {
    if ptr.is_null() {
        return Err("null string pointer".into());
    }
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .map(|s| s.to_string())
        .map_err(|e| format!("invalid utf8: {e}"))
}

/// Frees a UTF-8 C string previously allocated by `rose_core`.
///
/// # Safety
/// `ptr` must be a non-null pointer returned by a `rose_*` FFI function and freed at most once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

/// Computes the fast partial BLAKE3 document fingerprint for `path_utf8`.
///
/// # Safety
/// `path_utf8` must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_compute_fingerprint(path_utf8: *const c_char) -> *mut c_char {
    let path = match unsafe { read_c_str(path_utf8) } {
        Ok(s) => s,
        Err(e) => return to_c_json::<()>(Err(e)),
    };
    to_c_json(compute_doc_fingerprint(path).map_err(|e| e.to_string()))
}

/// Builds a `rosepdf://open?...` deep link URI.
///
/// # Safety
/// `doc_id_utf8` must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_build_deep_link(
    doc_id_utf8: *const c_char,
    page: u32,
) -> *mut c_char {
    let doc_id = match unsafe { read_c_str(doc_id_utf8) } {
        Ok(s) => s,
        Err(e) => return to_c_json::<()>(Err(e)),
    };
    let link = RoseDeepLink {
        doc_id,
        page,
        rect: None,
        annot_id: None,
    };
    to_c_json(Ok(link.to_uri()))
}

/// Merges document annotations into an existing (optional) Obsidian Markdown note.
///
/// # Safety
/// `doc_json_utf8` and `annots_json_utf8` must be valid NUL-terminated UTF-8 strings;
/// `existing_md_utf8` may be null.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_merge_obsidian_note(
    existing_md_utf8: *const c_char,
    doc_json_utf8: *const c_char,
    annots_json_utf8: *const c_char,
) -> *mut c_char {
    let existing = if existing_md_utf8.is_null() {
        None
    } else {
        match unsafe { read_c_str(existing_md_utf8) } {
            Ok(s) => Some(s),
            Err(e) => return to_c_json::<()>(Err(e)),
        }
    };
    let doc_str = match unsafe { read_c_str(doc_json_utf8) } {
        Ok(s) => s,
        Err(e) => return to_c_json::<()>(Err(e)),
    };
    let annots_str = match unsafe { read_c_str(annots_json_utf8) } {
        Ok(s) => s,
        Err(e) => return to_c_json::<()>(Err(e)),
    };

    let doc: DocumentRecord = match serde_json::from_str(&doc_str) {
        Ok(d) => d,
        Err(e) => return to_c_json::<()>(Err(format!("invalid doc json: {e}"))),
    };
    let annots: Vec<AnnotationRecord> = match serde_json::from_str(&annots_str) {
        Ok(a) => a,
        Err(e) => return to_c_json::<()>(Err(format!("invalid annots json: {e}"))),
    };

    to_c_json(Ok(merge_into_obsidian_note(existing.as_deref(), &doc, &annots)))
}

/// Persists (insert or update) a `DocumentRecord` JSON in SQLite.
///
/// # Safety
/// Both arguments must be valid NUL-terminated UTF-8 strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_db_upsert_document(
    db_path_utf8: *const c_char,
    doc_json_utf8: *const c_char,
) -> *mut c_char {
    let res = (|| -> Result<bool, String> {
        let db_path = unsafe { read_c_str(db_path_utf8)? };
        let doc_json = unsafe { read_c_str(doc_json_utf8)? };
        let doc: DocumentRecord =
            serde_json::from_str(&doc_json).map_err(|e| format!("invalid doc json: {e}"))?;
        let store = RoseStore::open(db_path).map_err(|e| e.to_string())?;
        store.upsert_document(&doc).map_err(|e| e.to_string())?;
        Ok(true)
    })();
    to_c_json(res)
}

/// Lists recent `DocumentRecord` items from SQLite ordered by `last_opened_ms DESC`.
///
/// # Safety
/// `db_path_utf8` must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_db_list_documents(
    db_path_utf8: *const c_char,
    limit: u32,
) -> *mut c_char {
    let res = (|| -> Result<Vec<DocumentRecord>, String> {
        let db_path = unsafe { read_c_str(db_path_utf8)? };
        let store = RoseStore::open(db_path).map_err(|e| e.to_string())?;
        store
            .list_recent_documents(limit as usize)
            .map_err(|e| e.to_string())
    })();
    to_c_json(res)
}

/// Removes a document from the library table.
///
/// # Safety
/// Both arguments must be valid NUL-terminated UTF-8 strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_db_delete_document(
    db_path_utf8: *const c_char,
    doc_id_utf8: *const c_char,
) -> *mut c_char {
    let res = (|| -> Result<bool, String> {
        let db_path = unsafe { read_c_str(db_path_utf8)? };
        let doc_id = unsafe { read_c_str(doc_id_utf8)? };
        let store = RoseStore::open(db_path).map_err(|e| e.to_string())?;
        store.delete_document(&doc_id).map_err(|e| e.to_string())?;
        Ok(true)
    })();
    to_c_json(res)
}

/// Saves or LWW-merges a single `InkStroke` JSON in SQLite.
///
/// # Safety
/// Both arguments must be valid NUL-terminated UTF-8 strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_db_save_ink_stroke(
    db_path_utf8: *const c_char,
    stroke_json_utf8: *const c_char,
) -> *mut c_char {
    let res = (|| -> Result<bool, String> {
        let db_path = unsafe { read_c_str(db_path_utf8)? };
        let stroke_json = unsafe { read_c_str(stroke_json_utf8)? };
        let stroke: InkStroke =
            serde_json::from_str(&stroke_json).map_err(|e| format!("invalid stroke json: {e}"))?;
        let store = RoseStore::open(db_path).map_err(|e| e.to_string())?;
        store.merge_ink_stroke(&stroke).map_err(|e| e.to_string())
    })();
    to_c_json(res)
}

/// Lists all non-deleted `InkStroke` items for a document.
///
/// # Safety
/// Both arguments must be valid NUL-terminated UTF-8 strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_db_list_ink_strokes(
    db_path_utf8: *const c_char,
    doc_id_utf8: *const c_char,
) -> *mut c_char {
    let res = (|| -> Result<Vec<InkStroke>, String> {
        let db_path = unsafe { read_c_str(db_path_utf8)? };
        let doc_id = unsafe { read_c_str(doc_id_utf8)? };
        let store = RoseStore::open(db_path).map_err(|e| e.to_string())?;
        store
            .list_all_ink_strokes(&doc_id)
            .map_err(|e| e.to_string())
    })();
    to_c_json(res)
}

/// Tombstones a single ink stroke (used for Undo while staying sync-safe).
///
/// # Safety
/// Both string pointers must be valid NUL-terminated UTF-8 strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_db_delete_ink_stroke(
    db_path_utf8: *const c_char,
    stroke_id_utf8: *const c_char,
    updated_at_ms: i64,
) -> *mut c_char {
    let res = (|| -> Result<bool, String> {
        let db_path = unsafe { read_c_str(db_path_utf8)? };
        let stroke_id = unsafe { read_c_str(stroke_id_utf8)? };
        let store = RoseStore::open(db_path).map_err(|e| e.to_string())?;
        store
            .tombstone_ink_stroke(&stroke_id, updated_at_ms)
            .map_err(|e| e.to_string())?;
        Ok(true)
    })();
    to_c_json(res)
}

/// Tombstones all ink strokes on a given PDF page.
///
/// # Safety
/// Both string pointers must be valid NUL-terminated UTF-8 strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_db_clear_page_ink(
    db_path_utf8: *const c_char,
    doc_id_utf8: *const c_char,
    page: u32,
    updated_at_ms: i64,
) -> *mut c_char {
    let res = (|| -> Result<bool, String> {
        let db_path = unsafe { read_c_str(db_path_utf8)? };
        let doc_id = unsafe { read_c_str(doc_id_utf8)? };
        let store = RoseStore::open(db_path).map_err(|e| e.to_string())?;
        store
            .tombstone_page_ink(&doc_id, page, updated_at_ms)
            .map_err(|e| e.to_string())?;
        Ok(true)
    })();
    to_c_json(res)
}

/// Saves or LWW-merges a text highlight / note `AnnotationRecord` JSON in SQLite.
///
/// # Safety
/// Both arguments must be valid NUL-terminated UTF-8 strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_db_save_annotation(
    db_path_utf8: *const c_char,
    annot_json_utf8: *const c_char,
) -> *mut c_char {
    let res = (|| -> Result<bool, String> {
        let db_path = unsafe { read_c_str(db_path_utf8)? };
        let annot_json = unsafe { read_c_str(annot_json_utf8)? };
        let annot: AnnotationRecord =
            serde_json::from_str(&annot_json).map_err(|e| format!("invalid annot json: {e}"))?;
        let store = RoseStore::open(db_path).map_err(|e| e.to_string())?;
        store.merge_annotation(&annot).map_err(|e| e.to_string())
    })();
    to_c_json(res)
}

/// Lists all non-deleted `AnnotationRecord` items for a document.
///
/// # Safety
/// Both arguments must be valid NUL-terminated UTF-8 strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_db_list_annotations(
    db_path_utf8: *const c_char,
    doc_id_utf8: *const c_char,
) -> *mut c_char {
    let res = (|| -> Result<Vec<AnnotationRecord>, String> {
        let db_path = unsafe { read_c_str(db_path_utf8)? };
        let doc_id = unsafe { read_c_str(doc_id_utf8)? };
        let store = RoseStore::open(db_path).map_err(|e| e.to_string())?;
        store.list_annotations(&doc_id).map_err(|e| e.to_string())
    })();
    to_c_json(res)
}

/// Tombstones an annotation by ID (sync-safe delete).
///
/// # Safety
/// Both string pointers must be valid NUL-terminated UTF-8 strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_db_delete_annotation(
    db_path_utf8: *const c_char,
    annot_id_utf8: *const c_char,
    updated_at_ms: i64,
) -> *mut c_char {
    let res = (|| -> Result<bool, String> {
        let db_path = unsafe { read_c_str(db_path_utf8)? };
        let annot_id = unsafe { read_c_str(annot_id_utf8)? };
        let store = RoseStore::open(db_path).map_err(|e| e.to_string())?;
        store
            .tombstone_annotation(&annot_id, updated_at_ms)
            .map_err(|e| e.to_string())?;
        Ok(true)
    })();
    to_c_json(res)
}
