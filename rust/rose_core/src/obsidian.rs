use crate::models::{AnnotationRecord, DocumentRecord, RoseDeepLink};

const BEGIN_MARKER: &str = "<!-- rosepdf:begin -->";
const END_MARKER: &str = "<!-- rosepdf:end -->";

/// Renders RosePDF annotations into Obsidian-flavored Markdown callouts with `rosepdf://` deep links.
pub fn render_obsidian_managed_block(
    doc: &DocumentRecord,
    annotations: &[AnnotationRecord],
) -> String {
    let mut out = String::new();
    out.push_str(BEGIN_MARKER);
    out.push('\n');

    if annotations.is_empty() {
        out.push_str("_暂无 RosePDF 摘录。_\n");
    } else {
        for annot in annotations.iter().filter(|a| !a.deleted) {
            let link = RoseDeepLink {
                doc_id: doc.doc_id.clone(),
                page: annot.page,
                rect: annot.rects.first().copied(),
                annot_id: Some(annot.id.clone()),
            };
            out.push_str(&format!(
                "> [!{}] {} · [p.{}]({})\n",
                annot.color.obsidian_callout(),
                annot.color.label_zh(),
                annot.page,
                link.to_uri()
            ));

            if let Some(ref quote) = annot.quoted_text {
                for line in quote.lines() {
                    out.push_str(&format!("> {}\n", line));
                }
            }
            if let Some(ref img) = annot.image_rel_path {
                out.push_str(&format!("> ![[{}]]\n", img));
            }
            if let Some(ref comment) = annot.comment {
                out.push_str(">\n");
                for line in comment.lines() {
                    out.push_str(&format!("> *{}*\n", line));
                }
            }
            out.push('\n');
        }
    }

    out.push_str(END_MARKER);
    out
}

/// Losslessly updates only the managed `<!-- rosepdf:begin --> ... <!-- rosepdf:end -->` region
/// inside an existing Obsidian note, leaving all user-authored reflections untouched.
pub fn merge_into_obsidian_note(
    existing_markdown: Option<&str>,
    doc: &DocumentRecord,
    annotations: &[AnnotationRecord],
) -> String {
    let block = render_obsidian_managed_block(doc, annotations);

    match existing_markdown {
        Some(existing) => {
            if let (Some(start), Some(end)) =
                (existing.find(BEGIN_MARKER), existing.find(END_MARKER))
            {
                if start < end {
                    let end_after = end + END_MARKER.len();
                    let mut merged = String::with_capacity(existing.len() + block.len());
                    merged.push_str(&existing[..start]);
                    merged.push_str(&block);
                    merged.push_str(&existing[end_after..]);
                    return merged;
                }
            }
            format!("{}\n\n## RosePDF 摘录\n\n{}\n", existing.trim_end(), block)
        }
        None => {
            let mut note = String::new();
            note.push_str("---\n");
            note.push_str(&format!("title: \"{}\"\n", doc.title.replace('"', "\\\"")));
            if let Some(ref citekey) = doc.citekey {
                note.push_str(&format!("citekey: {}\n", citekey));
            }
            if let Some(ref doi) = doc.doi {
                note.push_str(&format!("doi: \"{}\"\n", doi));
            }
            if let Some(ref zkey) = doc.zotero_key {
                note.push_str(&format!(
                    "zotero: \"zotero://select/library/items/{}\"\n",
                    zkey
                ));
            }
            note.push_str(&format!("rosepdf_id: \"{}\"\n", doc.doc_id));
            let progress = if doc.page_count > 0 {
                (doc.current_page * 100) / doc.page_count
            } else {
                0
            };
            note.push_str(&format!("progress: {}%\n", progress));
            note.push_str("---\n\n");
            note.push_str(&format!("# {}\n\n", doc.title));
            note.push_str("## 个人思考与双链\n\n\n## RosePDF 摘录\n\n");
            note.push_str(&block);
            note.push('\n');
            note
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::{AnnotationKind, DocKind, NormalizedRect, PaperPreset, SemanticColor};

    #[test]
    fn preserves_user_notes_during_incremental_update() {
        let doc = DocumentRecord {
            doc_id: "9f86d081884c7d65".into(),
            title: "Attention Is All You Need".into(),
            authors: Some("Vaswani et al.".into()),
            file_path: "attention.pdf".into(),
            file_size: 2_000_000,
            kind: DocKind::Paper,
            page_count: 15,
            current_page: 5,
            paper_preset: PaperPreset::RicePaper,
            zotero_key: Some("ABCD1234".into()),
            citekey: Some("vaswani2017attention".into()),
            doi: Some("10.48550/arXiv.1706.03762".into()),
            last_opened_ms: 1000,
        };
        let a1 = AnnotationRecord {
            id: "a1".into(),
            doc_id: doc.doc_id.clone(),
            page: 3,
            kind: AnnotationKind::Highlight,
            color: SemanticColor::AmberGold,
            rects: vec![NormalizedRect {
                x: 0.1,
                y: 0.2,
                w: 0.4,
                h: 0.03,
            }],
            quoted_text: Some("Scaled Dot-Product Attention".into()),
            comment: Some("关键缩放因子".into()),
            image_rel_path: None,
            updated_at_ms: 1000,
            device_id: "tablet".into(),
            deleted: false,
        };

        let initial = merge_into_obsidian_note(None, &doc, &[a1.clone()]);
        assert!(initial.contains("citekey: vaswani2017attention"));
        assert!(initial.contains("rosepdf://open?doc=9f86d081884c7d65&page=3"));

        let user_edited = initial.replace(
            "## 个人思考与双链\n",
            "## 个人思考与双链\n\n这篇论文和 [[Transformer]] 笔记直接关联。\n",
        );

        let a2 = AnnotationRecord {
            id: "a2".into(),
            page: 5,
            color: SemanticColor::CeruleanBlue,
            quoted_text: Some("Multi-Head Attention".into()),
            comment: None,
            ..a1.clone()
        };

        let updated = merge_into_obsidian_note(Some(&user_edited), &doc, &[a1, a2]);
        assert!(updated.contains("这篇论文和 [[Transformer]] 笔记直接关联。"));
        assert!(updated.contains("Multi-Head Attention"));
        assert!(updated.contains("> [!note] 方法公式"));
    }
}
