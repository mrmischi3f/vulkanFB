pub const SerializedScene = struct {
    header: Header,
    ContentTable: ContentTable,
};

pub const Header = extern struct {
    magicNum: u32,
    version: u8,
};

pub const ContentTable = extern struct {
    objectCount: u32,
    objectOffset: u32,
    cameraCount: u32,
    cameraOffset: u32,
    lightCount: u32,
    lightOffset: u32,
};
