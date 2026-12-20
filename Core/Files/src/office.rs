use crate::{check_archive, Result};
use office2pdf::config::{ConvertOptions, Format};
use roxmltree::{Document, Node};
use std::fs::File;
use std::io::{Cursor, Read, Write};
use std::path::Path;
use zip::{write::SimpleFileOptions, ZipArchive, ZipWriter};

pub fn render(input: &Path) -> Result<Vec<u8>> {
    let mut archive = ZipArchive::new(File::open(input)?)?;
    check_archive(&mut archive)?;
    let mut edits = Vec::new();
    for i in 0..archive.len() {
        let mut part = archive.by_index(i)?;
        let name = part.name()?.into_owned();
        if !name.contains("/charts/chart") || !name.ends_with(".xml") || part.size() > 8_000_000 {
            continue;
        }
        let mut xml = String::new();
        (&mut part).take(8_000_001).read_to_string(&mut xml)?;
        if let Some(changed) = bar_labels(&xml) {
            edits.push((i, changed));
        }
    }
    if edits.is_empty() {
        return Ok(office2pdf::convert(input)?.pdf);
    }

    // Rewrite only the in-memory package, preserving all unrelated OOXML parts.
    let mut writer = ZipWriter::new(Cursor::new(Vec::new()));
    let mut changes = edits.into_iter().peekable();
    for i in 0..archive.len() {
        let part = archive.by_index_raw(i)?;
        if let Some((_, xml)) = changes.next_if(|(index, _)| *index == i) {
            writer.start_file(part.name()?, SimpleFileOptions::default())?;
            writer.write_all(xml.as_bytes())?;
        } else {
            writer.raw_copy_file(part)?;
        }
    }
    let bytes = writer.finish()?.into_inner();
    let format = Format::from_extension(input.extension().and_then(|s| s.to_str()).unwrap_or(""))
        .ok_or("unsupported format")?;
    Ok(office2pdf::convert_bytes(&bytes, format, &ConvertOptions::default())?.pdf)
}

fn child<'a>(node: Node<'a, 'a>, name: &str) -> Option<Node<'a, 'a>> {
    node.children().find(|n| n.has_tag_name(name))
}

// office2pdf 0.12 reads series labels but ignores inherited chart labels.
// Its white fallback is invisible outside columns on the default white canvas.
fn bar_labels(xml: &str) -> Option<String> {
    let tree = Document::parse(xml).ok()?;
    let root = tree.root_element();
    let mut inserts = Vec::new();
    let mut outside = false;
    for chart in root.descendants().filter(|n| n.has_tag_name("barChart")) {
        let defaults = child(chart, "dLbls");
        for series in chart.children().filter(|n| n.has_tag_name("ser")) {
            let explicit = child(series, "dLbls");
            let Some(labels) = explicit.or(defaults) else {
                continue;
            };
            if !child(labels, "showVal")
                .is_some_and(|n| !matches!(n.attribute("val"), Some("0" | "false")))
            {
                continue;
            }
            if explicit.is_none() {
                if let Some(values) = child(series, "cat").or_else(|| child(series, "val")) {
                    inserts.push((values.range().start, xml[labels.range()].to_owned()));
                }
            }
            let stacked = child(chart, "grouping")
                .is_some_and(|n| matches!(n.attribute("val"), Some("stacked" | "percentStacked")));
            outside |= !stacked
                && child(labels, "dLblPos").is_none_or(|p| p.attribute("val") == Some("outEnd"));
        }
    }
    if outside && child(root, "spPr").is_none() {
        let fill = r#"<a:solidFill xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:srgbClr val="242424"/></a:solidFill>"#;
        if let Some(style) = child(root, "txPr") {
            if let Some(prop) = style.descendants().find(|n| n.has_tag_name("defRPr")) {
                if xml[prop.range()].ends_with("/>") && xml[prop.range()].starts_with("<a:defRPr") {
                    let mut text = xml.to_string();
                    text.replace_range(
                        prop.range().end - 2..prop.range().end,
                        &format!(">{fill}</a:defRPr>"),
                    );
                    return Some(apply_inserts(text, inserts));
                }
            }
        } else if let Some(chart) = child(root, "chart") {
            inserts.push((chart.range().end,format!(r#"<c:txPr xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:bodyPr/><a:lstStyle/><a:p><a:pPr><a:defRPr>{fill}</a:defRPr></a:pPr></a:p></c:txPr>"#)));
        }
    }
    (!inserts.is_empty()).then(|| apply_inserts(xml.to_owned(), inserts))
}

fn apply_inserts(mut xml: String, inserts: Vec<(usize, String)>) -> String {
    for (at, text) in inserts.into_iter().rev() {
        xml.insert_str(at, &text);
    }
    xml
}
