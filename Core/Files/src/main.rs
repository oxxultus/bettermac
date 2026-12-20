mod office;
use std::env;
use std::error::Error;
use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::path::{Component, Path, PathBuf};
use zip::{write::SimpleFileOptions, CompressionMethod, ZipArchive, ZipWriter};

type Result<T> = std::result::Result<T, Box<dyn Error>>;
const MAX_BYTES: u64 = 2_000_000_000;
const MAX_ENTRIES: usize = 10_000;

fn check_archive(reader: &mut ZipArchive<File>) -> Result<()> {
    if reader.is_empty() || reader.len() > MAX_ENTRIES {
        return Err("invalid entry count".into());
    }
    let mut left = MAX_BYTES;
    for i in 0..reader.len() {
        let file = reader.by_index_raw(i)?;
        left = left.checked_sub(file.size()).ok_or("archive too large")?;
        let path = file.enclosed_name().ok_or("unsafe path")?;
        if file.encrypted()
            || file.is_symlink()
            || file.name()?.contains(['\\', ':', '\0'])
            || !path.components().all(|c| matches!(c, Component::Normal(_)))
        {
            return Err("unsupported archive entry".into());
        }
    }
    Ok(())
}

fn unpack(input: &Path, output: &Path) -> Result<()> {
    let mut reader = ZipArchive::new(File::open(input)?)?;
    check_archive(&mut reader)?;
    fs::create_dir(output)?;
    for index in 0..reader.len() {
        let mut file = reader.by_index(index)?;
        let path = output.join(file.enclosed_name().ok_or("unsafe path")?);
        if file.is_dir() {
            fs::create_dir_all(path)?;
        } else {
            fs::create_dir_all(path.parent().ok_or("missing parent")?)?;
            let mut out = File::create_new(path)?;
            let size = file.size();
            if io::copy(&mut file.by_ref().take(size + 1), &mut out)? != size {
                return Err("invalid size".into());
            }
        }
    }
    Ok(())
}

fn pack(inputs: &[PathBuf], output: &Path) -> Result<()> {
    let mut writer = ZipWriter::new(File::create_new(output)?);
    let options = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);
    let mut left = MAX_BYTES;
    for path in inputs {
        let mut file = File::open(path)?;
        let name = path
            .file_name()
            .and_then(|n| n.to_str())
            .ok_or("invalid name")?;
        if name.contains(['\\', ':']) {
            return Err("unsupported name".into());
        }
        writer.start_file(name, options)?;
        let copied = io::copy(&mut Read::by_ref(&mut file).take(left + 1), &mut writer)?;
        left = left.checked_sub(copied).ok_or("archive too large")?;
    }
    writer.finish()?;
    Ok(())
}

fn render(input: &Path, output: &Path, office: bool) -> Result<()> {
    if input.metadata()?.len() > 128_000_000 {
        return Err("document too large".into());
    }
    if office {
        let pdf = office::render(input)?;
        File::create_new(output)?.write_all(&pdf)?;
        return Ok(());
    }
    if input
        .extension()
        .is_some_and(|s| s.eq_ignore_ascii_case("hwpx"))
    {
        check_archive(&mut ZipArchive::new(File::open(input)?)?)?;
    }
    let doc = rhwp::DocumentCore::from_bytes(&fs::read(input)?)?;
    if !(1..=2000).contains(&doc.page_count()) {
        return Err("invalid page count".into());
    }
    let pdf = doc.render_document_pdf_direct_native()?;
    File::create_new(output)?.write_all(&pdf)?;
    Ok(())
}

fn main() -> Result<()> {
    let mut args = env::args_os().skip(1);
    let command = args.next().ok_or("missing command")?;
    let output = PathBuf::from(args.next().ok_or("missing output")?);
    let inputs: Vec<PathBuf> = args.map(PathBuf::from).collect();
    if !output.is_absolute() || inputs.len() > 500 || inputs.is_empty() {
        return Err("invalid arguments".into());
    }
    for path in &inputs {
        if !path.is_absolute() || !path.symlink_metadata()?.is_file() {
            return Err("expected a file".into());
        }
    }
    match (command.to_str(), inputs.as_slice()) {
        (Some("zip"), _) => pack(&inputs, &output),
        (Some("unzip"), [input]) => unpack(input, &output),
        (Some("hwp"), [input]) => render(input, &output, false),
        (Some("office"), [input]) => render(input, &output, true),
        _ => Err("invalid command".into()),
    }
}
