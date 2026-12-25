use serde::{Deserialize, Serialize};

use crate::error::{RoseError, RoseResult};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DocKind {
    Book,
    Paper,
    Unknown,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PaperPreset {
    Original,
    RicePaper,
    Newsprint,
    WarmLamplight,
    NightCyanotype,
}

/// Prussian Blossom artwork-derived semantic highlight palette.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SemanticColor {
    /// Core definition / conclusion -> Obsidian [!important]
    AmberGold,
    /// Method / key equation -> Obsidian [!note]
    CeruleanBlue,
    /// Experiment / evidence -> Obsidian [!tip]
    SproutGreen,
    /// Critique / limitation -> Obsidian [!warning]
    CoralRed,
    /// Cross-reference / idea -> Obsidian [!quote]
    MoonViolet,
}

impl SemanticColor {
    pub fn obsidian_callout(self) -> &'static str {
        match self {
            SemanticColor::AmberGold => "important",
            SemanticColor::CeruleanBlue => "note",
            SemanticColor::SproutGreen => "tip",
            SemanticColor::CoralRed => "warning",
            SemanticColor::MoonViolet => "quote",
        }
    }

    pub fn label_zh(self) -> &'static str {
        match self {
            SemanticColor::AmberGold => "核心定义",
            SemanticColor::CeruleanBlue => "方法公式",
            SemanticColor::SproutGreen => "实验证据",
            SemanticColor::CoralRed => "质疑局限",
            SemanticColor::MoonViolet => "关联灵感",
        }
    }
}

/// Resolution-independent rectangle in normalized PDF page coordinates [0.0, 1.0].
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct NormalizedRect {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AnnotationKind {
    Highlight,
    Underline,
    AreaClip,
    Note,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DocumentRecord {
    pub doc_id: String,
    pub title: String,
    pub authors: Option<String>,
    pub file_path: String,
    pub file_size: u64,
    pub kind: DocKind,
    pub page_count: u32,
    pub current_page: u32,
    pub paper_preset: PaperPreset,
    pub zotero_key: Option<String>,
    pub citekey: Option<String>,
    pub doi: Option<String>,
    pub last_opened_ms: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AnnotationRecord {
    pub id: String,
    pub doc_id: String,
    pub page: u32,
    pub kind: AnnotationKind,
    pub color: SemanticColor,
    pub rects: Vec<NormalizedRect>,
    pub quoted_text: Option<String>,
    pub comment: Option<String>,
    pub image_rel_path: Option<String>,
    pub updated_at_ms: i64,
    pub device_id: String,
    pub deleted: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct InkPoint {
    pub x: f32,
    pub y: f32,
    pub pressure: f32,
    pub tilt_x: f32,
    pub tilt_y: f32,
    pub t_ms: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum InkTool {
    FountainPen,
    Ballpoint,
    Highlighter,
    Pencil,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct InkStroke {
    pub id: String,
    pub doc_id: String,
    pub page: u32,
    pub tool: InkTool,
    pub color_argb: u32,
    pub base_width: f32,
    pub points: Vec<InkPoint>,
    pub updated_at_ms: i64,
    pub device_id: String,
    pub deleted: bool,
}

/// Deep link payload for `rosepdf://open?doc=...&page=...&rect=...&annot=...`.
#[derive(Debug, Clone, PartialEq)]
pub struct RoseDeepLink {
    pub doc_id: String,
    pub page: u32,
    pub rect: Option<NormalizedRect>,
    pub annot_id: Option<String>,
}

impl RoseDeepLink {
    pub fn to_uri(&self) -> String {
        let mut uri = format!("rosepdf://open?doc={}&page={}", self.doc_id, self.page);
        if let Some(r) = self.rect {
            uri.push_str(&format!(
                "&rect={:.4},{:.4},{:.4},{:.4}",
                r.x, r.y, r.w, r.h
            ));
        }
        if let Some(ref annot) = self.annot_id {
            uri.push_str(&format!("&annot={}", annot));
        }
        uri
    }

    pub fn parse(uri: &str) -> RoseResult<Self> {
        let rest = uri
            .strip_prefix("rosepdf://open?")
            .ok_or_else(|| RoseError::InvalidUri(uri.to_string()))?;

        let mut doc_id = None;
        let mut page = None;
        let mut rect = None;
        let mut annot_id = None;

        for pair in rest.split('&') {
            if let Some((k, v)) = pair.split_once('=') {
                match k {
                    "doc" => doc_id = Some(v.to_string()),
                    "page" => {
                        page = Some(
                            v.parse::<u32>()
                                .map_err(|_| RoseError::InvalidUri(uri.to_string()))?,
                        )
                    }
                    "rect" => {
                        let parts: Vec<f32> = v
                            .split(',')
                            .map(|s| s.parse::<f32>())
                            .collect::<Result<Vec<_>, _>>()
                            .map_err(|_| RoseError::InvalidUri(uri.to_string()))?;
                        if parts.len() != 4 {
                            return Err(RoseError::InvalidUri(uri.to_string()));
                        }
                        rect = Some(NormalizedRect {
                            x: parts[0],
                            y: parts[1],
                            w: parts[2],
                            h: parts[3],
                        });
                    }
                    "annot" => annot_id = Some(v.to_string()),
                    _ => {}
                }
            }
        }

        Ok(Self {
            doc_id: doc_id.ok_or_else(|| RoseError::InvalidUri(uri.to_string()))?,
            page: page.ok_or_else(|| RoseError::InvalidUri(uri.to_string()))?,
            rect,
            annot_id,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn deep_link_roundtrip() {
        let link = RoseDeepLink {
            doc_id: "9f86d081884c7d65".into(),
            page: 4,
            rect: Some(NormalizedRect {
                x: 0.12,
                y: 0.45,
                w: 0.48,
                h: 0.22,
            }),
            annot_id: Some("annot-1".into()),
        };
        let uri = link.to_uri();
        let parsed = RoseDeepLink::parse(&uri).unwrap();
        assert_eq!(parsed.doc_id, link.doc_id);
        assert_eq!(parsed.page, link.page);
        assert_eq!(parsed.annot_id, link.annot_id);
        let pr = parsed.rect.unwrap();
        assert!((pr.x - 0.12).abs() < 1e-3);
        assert!((pr.h - 0.22).abs() < 1e-3);
    }
}
