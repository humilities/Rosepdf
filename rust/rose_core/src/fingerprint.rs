use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::path::Path;

use serde::{Deserialize, Serialize};

use crate::error::RoseResult;

const SAMPLE_CHUNK_SIZE: usize = 64 * 1024; // 64 KiB

/// Fast, path-independent identity of a PDF file.
///
/// Computed as BLAKE3(file_size_le || head_64KiB || middle_64KiB || tail_64KiB).
/// For files <= 192 KiB, hashes the entire file directly.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DocFingerprint {
    /// 16-hex-char short ID used in filenames, sidecars, and `rosepdf://` URIs.
    pub doc_id: String,
    /// Full 64-hex-char BLAKE3 digest.
    pub full_hash: String,
    /// File size in bytes.
    pub file_size: u64,
}

pub fn compute_doc_fingerprint(path: impl AsRef<Path>) -> RoseResult<DocFingerprint> {
    let mut file = File::open(path.as_ref())?;
    let file_size = file.metadata()?.len();

    let mut hasher = blake3::Hasher::new();
    hasher.update(&file_size.to_le_bytes());

    let full_sample_threshold = (SAMPLE_CHUNK_SIZE * 3) as u64;
    if file_size <= full_sample_threshold {
        let mut buf = Vec::with_capacity(file_size as usize);
        file.read_to_end(&mut buf)?;
        hasher.update(&buf);
    } else {
        let mut buf = vec![0u8; SAMPLE_CHUNK_SIZE];

        // 1. Head 64 KiB
        file.seek(SeekFrom::Start(0))?;
        file.read_exact(&mut buf)?;
        hasher.update(&buf);

        // 2. Middle 64 KiB
        let mid_offset = (file_size / 2).saturating_sub((SAMPLE_CHUNK_SIZE / 2) as u64);
        file.seek(SeekFrom::Start(mid_offset))?;
        file.read_exact(&mut buf)?;
        hasher.update(&buf);

        // 3. Tail 64 KiB
        let tail_offset = file_size - SAMPLE_CHUNK_SIZE as u64;
        file.seek(SeekFrom::Start(tail_offset))?;
        file.read_exact(&mut buf)?;
        hasher.update(&buf);
    }

    let full_hash = hasher.finalize().to_hex().to_string();
    let doc_id = full_hash[..16].to_string();

    Ok(DocFingerprint {
        doc_id,
        full_hash,
        file_size,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;
    use tempfile::NamedTempFile;

    #[test]
    fn small_and_large_files_produce_stable_fingerprints() {
        let mut small = NamedTempFile::new().unwrap();
        small.write_all(b"%PDF-1.7 RosePDF sample").unwrap();
        let fp1 = compute_doc_fingerprint(small.path()).unwrap();
        let fp2 = compute_doc_fingerprint(small.path()).unwrap();
        assert_eq!(fp1, fp2);
        assert_eq!(fp1.doc_id.len(), 16);

        let mut large = NamedTempFile::new().unwrap();
        let chunk = vec![0x42u8; 256 * 1024];
        large.write_all(&chunk).unwrap();
        let fp_large = compute_doc_fingerprint(large.path()).unwrap();
        assert_eq!(fp_large.file_size, 256 * 1024);
        assert_ne!(fp_large.doc_id, fp1.doc_id);
    }
}
