use std::ffi::{CStr, CString};
use std::os::raw::c_char;

use serde::Serialize;

use crate::fingerprint::compute_doc_fingerprint;
use crate::models::{AnnotationRecord, DocumentRecord, RoseDeepLink};
use crate::obsidian::merge_into_obsidian_note;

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
    if path_utf8.is_null() {
        return to_c_json::<()>(Err("null path".into()));
    }
    let path = match unsafe { CStr::from_ptr(path_utf8) }.to_str() {
        Ok(s) => s,
        Err(e) => return to_c_json::<()>(Err(format!("invalid utf8: {e}"))),
    };
    to_c_json(compute_doc_fingerprint(path).map_err(|e| e.to_string()))
}

/// Builds a `rosepdf://open?...` deep link URI from a JSON-encoded `RoseDeepLink` payload.
///
/// # Safety
/// `doc_id_utf8` must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rose_build_deep_link(
    doc_id_utf8: *const c_char,
    page: u32,
) -> *mut c_char {
    if doc_id_utf8.is_null() {
        return to_c_json::<()>(Err("null doc_id".into()));
    }
    let doc_id = match unsafe { CStr::from_ptr(doc_id_utf8) }.to_str() {
        Ok(s) => s.to_string(),
        Err(e) => return to_c_json::<()>(Err(format!("invalid utf8: {e}"))),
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
    if doc_json_utf8.is_null() || annots_json_utf8.is_null() {
        return to_c_json::<()>(Err("null json argument".into()));
    }
    let existing = if existing_md_utf8.is_null() {
        None
    } else {
        match unsafe { CStr::from_ptr(existing_md_utf8) }.to_str() {
            Ok(s) => Some(s),
            Err(e) => return to_c_json::<()>(Err(format!("invalid utf8: {e}"))),
        }
    };
    let doc_str = match unsafe { CStr::from_ptr(doc_json_utf8) }.to_str() {
        Ok(s) => s,
        Err(e) => return to_c_json::<()>(Err(format!("invalid utf8: {e}"))),
    };
    let annots_str = match unsafe { CStr::from_ptr(annots_json_utf8) }.to_str() {
        Ok(s) => s,
        Err(e) => return to_c_json::<()>(Err(format!("invalid utf8: {e}"))),
    };

    let doc: DocumentRecord = match serde_json::from_str(doc_str) {
        Ok(d) => d,
        Err(e) => return to_c_json::<()>(Err(format!("invalid doc json: {e}"))),
    };
    let annots: Vec<AnnotationRecord> = match serde_json::from_str(annots_str) {
        Ok(a) => a,
        Err(e) => return to_c_json::<()>(Err(format!("invalid annots json: {e}"))),
    };

    to_c_json(Ok(merge_into_obsidian_note(existing, &doc, &annots)))
}
