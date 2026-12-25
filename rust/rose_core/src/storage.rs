use std::fs::{self, File};
use std::io::{BufRead, BufReader, Write};
use std::path::Path;

use rusqlite::{params, Connection};

use crate::error::RoseResult;
use crate::models::{AnnotationRecord, DocumentRecord, InkStroke};

pub struct RoseStore {
    conn: Connection,
}

impl RoseStore {
    pub fn open(db_path: impl AsRef<Path>) -> RoseResult<Self> {
        if let Some(parent) = db_path.as_ref().parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)?;
            }
        }
        let conn = Connection::open(db_path)?;
        let store = Self { conn };
        store.init_schema()?;
        Ok(store)
    }

    pub fn open_in_memory() -> RoseResult<Self> {
        let conn = Connection::open_in_memory()?;
        let store = Self { conn };
        store.init_schema()?;
        Ok(store)
    }

    fn init_schema(&self) -> RoseResult<()> {
        self.conn.execute_batch(
            r#"
            PRAGMA journal_mode = WAL;
            PRAGMA foreign_keys = ON;

            CREATE TABLE IF NOT EXISTS documents (
                doc_id TEXT PRIMARY KEY,
                payload_json TEXT NOT NULL,
                last_opened_ms INTEGER NOT NULL
            );

            CREATE TABLE IF NOT EXISTS annotations (
                id TEXT PRIMARY KEY,
                doc_id TEXT NOT NULL,
                page INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL,
                deleted INTEGER NOT NULL DEFAULT 0,
                payload_json TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_annotations_doc_page
                ON annotations (doc_id, page);

            CREATE TABLE IF NOT EXISTS ink_strokes (
                id TEXT PRIMARY KEY,
                doc_id TEXT NOT NULL,
                page INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL,
                deleted INTEGER NOT NULL DEFAULT 0,
                payload_json TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_ink_doc_page
                ON ink_strokes (doc_id, page);
            "#,
        )?;
        Ok(())
    }

    pub fn upsert_document(&self, doc: &DocumentRecord) -> RoseResult<()> {
        let json = serde_json::to_string(doc)?;
        self.conn.execute(
            r#"
            INSERT INTO documents (doc_id, payload_json, last_opened_ms)
            VALUES (?1, ?2, ?3)
            ON CONFLICT(doc_id) DO UPDATE SET
                payload_json = excluded.payload_json,
                last_opened_ms = excluded.last_opened_ms
            "#,
            params![doc.doc_id, json, doc.last_opened_ms],
        )?;
        Ok(())
    }

    pub fn delete_document(&self, doc_id: &str) -> RoseResult<()> {
        self.conn
            .execute("DELETE FROM documents WHERE doc_id = ?1", params![doc_id])?;
        Ok(())
    }

    pub fn list_recent_documents(&self, limit: usize) -> RoseResult<Vec<DocumentRecord>> {
        let mut stmt = self.conn.prepare(
            "SELECT payload_json FROM documents ORDER BY last_opened_ms DESC LIMIT ?1",
        )?;
        let rows = stmt.query_map(params![limit as i64], |r| r.get::<_, String>(0))?;
        let mut out = Vec::new();
        for row in rows {
            out.push(serde_json::from_str(&row?)?);
        }
        Ok(out)
    }

    /// Last-Write-Wins (LWW) upsert by `updated_at_ms` for conflict-free cross-device sync.
    pub fn merge_annotation(&self, annot: &AnnotationRecord) -> RoseResult<bool> {
        let json = serde_json::to_string(annot)?;
        let changed = self.conn.execute(
            r#"
            INSERT INTO annotations (id, doc_id, page, updated_at_ms, deleted, payload_json)
            VALUES (?1, ?2, ?3, ?4, ?5, ?6)
            ON CONFLICT(id) DO UPDATE SET
                page = excluded.page,
                updated_at_ms = excluded.updated_at_ms,
                deleted = excluded.deleted,
                payload_json = excluded.payload_json
            WHERE excluded.updated_at_ms >= annotations.updated_at_ms
            "#,
            params![
                annot.id,
                annot.doc_id,
                annot.page as i64,
                annot.updated_at_ms,
                i32::from(annot.deleted),
                json
            ],
        )?;
        Ok(changed > 0)
    }

    pub fn list_annotations(&self, doc_id: &str) -> RoseResult<Vec<AnnotationRecord>> {
        let mut stmt = self.conn.prepare(
            "SELECT payload_json FROM annotations WHERE doc_id = ?1 AND deleted = 0 ORDER BY page ASC, updated_at_ms ASC",
        )?;
        let rows = stmt.query_map(params![doc_id], |r| r.get::<_, String>(0))?;
        let mut out = Vec::new();
        for row in rows {
            out.push(serde_json::from_str(&row?)?);
        }
        Ok(out)
    }

    pub fn tombstone_annotation(&self, id: &str, updated_at_ms: i64) -> RoseResult<()> {
        self.conn.execute(
            "UPDATE annotations SET deleted = 1, updated_at_ms = ?2 WHERE id = ?1 AND ?2 >= updated_at_ms",
            params![id, updated_at_ms],
        )?;
        Ok(())
    }

    /// Last-Write-Wins merge for vector ink strokes.
    pub fn merge_ink_stroke(&self, stroke: &InkStroke) -> RoseResult<bool> {
        let json = serde_json::to_string(stroke)?;
        let changed = self.conn.execute(
            r#"
            INSERT INTO ink_strokes (id, doc_id, page, updated_at_ms, deleted, payload_json)
            VALUES (?1, ?2, ?3, ?4, ?5, ?6)
            ON CONFLICT(id) DO UPDATE SET
                page = excluded.page,
                updated_at_ms = excluded.updated_at_ms,
                deleted = excluded.deleted,
                payload_json = excluded.payload_json
            WHERE excluded.updated_at_ms >= ink_strokes.updated_at_ms
            "#,
            params![
                stroke.id,
                stroke.doc_id,
                stroke.page as i64,
                stroke.updated_at_ms,
                i32::from(stroke.deleted),
                json
            ],
        )?;
        Ok(changed > 0)
    }

    pub fn list_ink_strokes(&self, doc_id: &str, page: u32) -> RoseResult<Vec<InkStroke>> {
        let mut stmt = self.conn.prepare(
            "SELECT payload_json FROM ink_strokes WHERE doc_id = ?1 AND page = ?2 AND deleted = 0 ORDER BY updated_at_ms ASC",
        )?;
        let rows = stmt.query_map(params![doc_id, page as i64], |r| r.get::<_, String>(0))?;
        let mut out = Vec::new();
        for row in rows {
            out.push(serde_json::from_str(&row?)?);
        }
        Ok(out)
    }

    pub fn list_all_ink_strokes(&self, doc_id: &str) -> RoseResult<Vec<InkStroke>> {
        let mut stmt = self.conn.prepare(
            "SELECT payload_json FROM ink_strokes WHERE doc_id = ?1 AND deleted = 0 ORDER BY page ASC, updated_at_ms ASC",
        )?;
        let rows = stmt.query_map(params![doc_id], |r| r.get::<_, String>(0))?;
        let mut out = Vec::new();
        for row in rows {
            out.push(serde_json::from_str(&row?)?);
        }
        Ok(out)
    }

    pub fn tombstone_ink_stroke(&self, id: &str, updated_at_ms: i64) -> RoseResult<()> {
        self.conn.execute(
            "UPDATE ink_strokes SET deleted = 1, updated_at_ms = ?2 WHERE id = ?1 AND ?2 >= updated_at_ms",
            params![id, updated_at_ms],
        )?;
        Ok(())
    }

    pub fn tombstone_page_ink(&self, doc_id: &str, page: u32, updated_at_ms: i64) -> RoseResult<()> {
        self.conn.execute(
            "UPDATE ink_strokes SET deleted = 1, updated_at_ms = ?3 WHERE doc_id = ?1 AND page = ?2",
            params![doc_id, page as i64, updated_at_ms],
        )?;
        Ok(())
    }

    /// Exports all annotations (including tombstones) for a document to a sidecar JSONL file.
    pub fn export_annotations_sidecar(
        &self,
        doc_id: &str,
        sidecar_path: impl AsRef<Path>,
    ) -> RoseResult<usize> {
        if let Some(parent) = sidecar_path.as_ref().parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)?;
            }
        }
        let mut stmt = self.conn.prepare(
            "SELECT payload_json FROM annotations WHERE doc_id = ?1 ORDER BY updated_at_ms ASC",
        )?;
        let rows = stmt.query_map(params![doc_id], |r| r.get::<_, String>(0))?;
        let mut file = File::create(sidecar_path)?;
        let mut count = 0;
        for row in rows {
            writeln!(file, "{}", row?)?;
            count += 1;
        }
        Ok(count)
    }

    /// Imports and LWW-merges annotations from a sidecar JSONL file synced via WebDAV/Syncthing.
    pub fn import_annotations_sidecar(&self, sidecar_path: impl AsRef<Path>) -> RoseResult<usize> {
        let file = File::open(sidecar_path)?;
        let reader = BufReader::new(file);
        let mut applied = 0;
        for line in reader.lines() {
            let line = line?;
            if line.trim().is_empty() {
                continue;
            }
            let annot: AnnotationRecord = serde_json::from_str(&line)?;
            if self.merge_annotation(&annot)? {
                applied += 1;
            }
        }
        Ok(applied)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::{AnnotationKind, NormalizedRect, SemanticColor};
    use tempfile::tempdir;

    #[test]
    fn lww_annotation_merge_and_sidecar_sync() {
        let store = RoseStore::open_in_memory().unwrap();
        let older = AnnotationRecord {
            id: "a1".into(),
            doc_id: "doc123".into(),
            page: 2,
            kind: AnnotationKind::Highlight,
            color: SemanticColor::AmberGold,
            rects: vec![NormalizedRect {
                x: 0.1,
                y: 0.2,
                w: 0.5,
                h: 0.05,
            }],
            quoted_text: Some("Original quote".into()),
            comment: Some("v1".into()),
            image_rel_path: None,
            updated_at_ms: 1000,
            device_id: "win".into(),
            deleted: false,
        };
        let newer = AnnotationRecord {
            comment: Some("v2 from tablet".into()),
            updated_at_ms: 2000,
            device_id: "android-tab".into(),
            ..older.clone()
        };

        assert!(store.merge_annotation(&newer).unwrap());
        // Older update must not overwrite newer state
        assert!(!store.merge_annotation(&older).unwrap());

        let items = store.list_annotations("doc123").unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].comment.as_deref(), Some("v2 from tablet"));

        let dir = tempdir().unwrap();
        let sidecar = dir.path().join("doc123.annotations.jsonl");
        assert_eq!(store.export_annotations_sidecar("doc123", &sidecar).unwrap(), 1);

        let peer = RoseStore::open_in_memory().unwrap();
        assert_eq!(peer.import_annotations_sidecar(&sidecar).unwrap(), 1);
        assert_eq!(peer.list_annotations("doc123").unwrap()[0].id, "a1");
    }
}
