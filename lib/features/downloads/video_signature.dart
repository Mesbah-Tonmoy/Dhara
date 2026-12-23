/// The containers a video may be, each with the one reader of mpv's that
/// is to read it.
///
/// Left to itself the player goes by what a file holds, not by its name,
/// and tries its readers one after the other. Some of them read lists: a
/// text saved as "film.mkv" that is a playlist, a cue sheet or one of
/// mpv's edit lists makes it open whatever the list names, another file of
/// this PC or an address on any host (seen with the libmpv the app ships;
/// `load-unsafe-playlists=no` does not stop a list that lies on the disk).
/// A server can send such a list in place of a video just as well. So the
/// start of a video is looked at first ([videoContainerOf]), of a saved
/// file and of a video on a server alike, and the player is then told to
/// read it as that container and as nothing else ([mpvOptions]): a reader
/// of video files follows no list.
enum VideoContainer {
  /// Matroska and WebM, read by mpv's own reader.
  matroska('mkv'),

  /// MP4, M4V and QuickTime.
  mp4('lavf', 'mov'),
  avi('lavf', 'avi'),

  /// ASF, which a WMV file is.
  asf('lavf', 'asf'),
  flv('lavf', 'flv'),

  /// An MPEG program stream.
  mpegPs('lavf', 'mpeg'),

  /// A bare MPEG video stream.
  mpegVideo('lavf', 'mpegvideo'),

  /// An MPEG transport stream, M2TS included.
  mpegTs('lavf', 'mpegts');

  const VideoContainer(this.demuxer, [this.lavfFormat = '']);

  /// mpv's `demuxer`: its own Matroska reader, or FFmpeg's (`lavf`).
  final String demuxer;

  /// mpv's `demuxer-lavf-format`: which of FFmpeg's readers. Without it
  /// FFmpeg would choose, and it has readers of lists as well.
  final String lavfFormat;

  /// What the player is set to before it opens a video of this kind.
  Map<String, String> get mpvOptions => {
    'demuxer': demuxer,
    'demuxer-lavf-format': lavfFormat,
  };
}

/// What the player is set to before it is told anything: it would find
/// out by itself what it is given, and follow a list. No video is opened
/// so; the tests open one this way to show what the setting keeps out.
const anyContainerMpvOptions = <String, String>{
  'demuxer': '',
  'demuxer-lavf-format': '',
};

/// How many bytes from the start of a file [videoContainerOf] wants to see.
/// It makes do with fewer, but then cannot tell a transport stream.
const videoSignatureBytes = 1024;

/// The container the file that starts with [head] is, or `null` if it does
/// not start as a video file does (BRIEF section 7, Player).
///
/// Every signature is looked for at a fixed place. A list is text, and its
/// first bytes say what it is too (`#EXTM3U`, `# mpv EDL v0`, a cue
/// sheet's `REM` or `FILE`); none of the signatures below can stand where
/// those must, with one exception that [VideoContainer.mpvOptions] covers:
/// the four bytes before the first packet of an M2TS file can be anything.
VideoContainer? videoContainerOf(List<int> head) {
  bool at(int offset, List<int> bytes) {
    if (head.length < offset + bytes.length) return false;
    for (final (index, byte) in bytes.indexed) {
      if (head[offset + index] != byte) return false;
    }
    return true;
  }

  bool text(int offset, String ascii) => at(offset, ascii.codeUnits);

  // The EBML header.
  if (at(0, const [0x1a, 0x45, 0xdf, 0xa3])) return VideoContainer.matroska;

  // A box: four bytes of length, then its type. A file made by a camera
  // or an old program may start with another box than "ftyp". The length
  // must start with a zero byte, which no text does: "REM free" is how a
  // cue sheet can begin.
  if (at(0, const [0x00])) {
    for (final box in const ['ftyp', 'moov', 'mdat', 'free', 'skip', 'wide']) {
      if (text(4, box)) return VideoContainer.mp4;
    }
  }

  if (text(0, 'RIFF') && text(8, 'AVI ')) return VideoContainer.avi;

  // The header object's GUID.
  if (at(0, const [
    0x30, 0x26, 0xb2, 0x75, 0x8e, 0x66, 0xcf, 0x11, //
    0xa6, 0xd9, 0x00, 0xaa, 0x00, 0x62, 0xce, 0x6c,
  ])) {
    return VideoContainer.asf;
  }

  if (at(0, const [0x46, 0x4c, 0x56, 0x01])) return VideoContainer.flv;

  // A pack header, or the sequence header of a bare video stream.
  if (at(0, const [0x00, 0x00, 0x01, 0xba])) return VideoContainer.mpegPs;
  if (at(0, const [0x00, 0x00, 0x01, 0xb3])) return VideoContainer.mpegVideo;

  // A sync byte at the start of every packet. Packets are 188 bytes long,
  // 204 with error correction, and in an M2TS file 192 with four bytes in
  // front of each.
  for (final (first, length) in const [(0, 188), (0, 204), (4, 192)]) {
    if (head.length > first + 2 * length &&
        head[first] == 0x47 &&
        head[first + length] == 0x47 &&
        head[first + 2 * length] == 0x47) {
      return VideoContainer.mpegTs;
    }
  }
  return null;
}
