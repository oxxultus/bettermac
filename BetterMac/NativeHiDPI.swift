import Foundation

/// macOS matches display overrides by vendor/product, never by transient CG display ID.
struct NativeDisplayModel: Equatable, Hashable {
    let vendor: UInt32
    let product: UInt32

    init?(vendor: UInt32, product: UInt32) {
        guard (1...0xffff).contains(vendor), (1...0xffff).contains(product) else { return nil }
        self.vendor = vendor
        self.product = product
    }

    var directory: String { "DisplayVendorID-" + String(vendor, radix: 16) }
    var filename: String { "DisplayProductID-" + String(product, radix: 16) }
    var path: String { "/Library/Displays/Contents/Resources/Overrides/\(directory)/\(filename)" }

    enum Registration: Equatable {
        case absent
        case managed(DisplaySize)
        case conflict
    }

    func registration() -> Registration {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: path)
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  let count = attributes[.size] as? NSNumber, count.intValue <= 4096 else { return .conflict }
            return registration(for: try Data(contentsOf: URL(fileURLWithPath: path)))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return .absent
        } catch { return .conflict }
    }

    func registration(for data: Data) -> Registration {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let modes = plist["scale-resolutions"] as? [Data], modes.count == 1, let bytes = modes.first,
              bytes.count == 12 else { return .conflict }
        let w = bytes.prefix(4).reduce(0) { $0 * 256 + Int($1) }
        let h = bytes.dropFirst(4).prefix(4).reduce(0) { $0 * 256 + Int($1) }
        let size = DisplaySize(width: w / 2, height: h / 2)
        // A profile changed by another app is no longer ours to remove.
        guard profile(for: size) == data else { return .conflict }
        return .managed(size)
    }

    func profile(for size: DisplaySize) -> Data? {
        guard size.scaled(to: size.width) == size else { return nil }
        var mode = Data()
        // scale-resolutions stores the 2x backing dimensions and flags as big-endian words.
        for word in [size.doubled.width, size.doubled.height, 1] {
            withUnsafeBytes(of: UInt32(word).bigEndian) { mode.append(contentsOf: $0) }
        }
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <!-- BetterMac native HiDPI v1 -->
        <plist version="1.0"><dict>
        <key>DisplayVendorID</key><integer>\(vendor)</integer>
        <key>DisplayProductID</key><integer>\(product)</integer>
        <key>scale-resolutions</key><array><data>\(mode.base64EncodedString())</data></array>
        </dict></plist>
        """
        return Data((xml + "\n").utf8)
    }

    enum Action { case install, remove }

    func maintenanceScript(_ action: Action, size: DisplaySize) -> String? {
        guard let contents = profile(for: size) else { return nil }
        // Interpolate only generated hex IDs and base64. Never run a user-writable script as root.
        return #"""
        set -eu
        umask 022
        root=/Library
        action=\#(action == .install ? "install" : "remove")
        fail() { echo "$1" >&2; exit 1; }
        dir="$root"
        for component in Displays Contents Resources Overrides \#(directory); do
            dir="$dir/$component"
            [ ! -L "$dir" ] || fail '디스플레이 설정 경로에 심볼릭 링크가 있습니다.'
            if [ ! -e "$dir" ]; then
                [ "$action" = install ] || fail '제거할 설정이 없습니다.'
                /bin/mkdir -m 755 "$dir"
            fi
            [ -d "$dir" ] && [ "$(/usr/bin/stat -f '%u' "$dir")" = 0 ] || fail '디스플레이 설정 폴더의 소유자를 확인하세요.'
            mode=$(/usr/bin/stat -f '%Lp' "$dir")
            [ $((0$mode & 0022)) -eq 0 ] || fail '디스플레이 설정 폴더의 쓰기 권한을 확인하세요.'
        done
        path="$dir/\#(filename)"
        [ ! -L "$path" ] || fail '다른 설정에 연결된 파일은 변경하지 않습니다.'
        tmp=$(/usr/bin/mktemp "$dir/.bettermac.XXXXXX")
        trap '/bin/rm -f "$tmp"' EXIT
        printf '%s' '\#(contents.base64EncodedString())' | /usr/bin/base64 -D >"$tmp"
        /usr/bin/plutil -lint -s "$tmp"
        if [ "$action" = install ]; then
            [ ! -e "$path" ] || fail '기존 디스플레이 설정을 덮어쓸 수 없습니다.'
            /bin/chmod 644 "$tmp"
            /bin/ln "$tmp" "$path"
        else
            [ -f "$path" ] && /usr/bin/cmp -s "$tmp" "$path" || fail '기존 설정이 변경되어 제거하지 않았습니다.'
            /bin/rm "$path"
        fi
        """#
    }
}
