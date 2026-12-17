jest.mock("react-native", () => {
  class NativeEventEmitter {
    addListener() {
      return { remove() {} };
    }
  }
  return {
    NativeEventEmitter,
    Platform: { OS: "android" },
    TurboModuleRegistry: { getEnforcing: () => ({}) },
  };
});

jest.mock("../src/MediaStoreModule", () => ({
  __esModule: true,
  default: {
    getAudio: jest.fn(),
    getVideos: jest.fn(),
    getImages: jest.fn(),
    getDocuments: jest.fn(),
    writeFileContents: jest.fn(),
    fileExists: jest.fn(),
    getPathByUri: jest.fn(),
    getReplayGain: jest.fn(),
  },
}));

import { Platform } from "react-native";
import NativeModule from "../src/MediaStoreModule";
import {
  getLibrary,
  SortField,
  SortOrder,
  writeFileContents,
  fileExists,
  getPathByUri,
  getReplayGain,
  getPlaybackGainDb,
  resolveReplayGainDb,
} from "../src/index";

type MockNative = {
  getAudio: jest.Mock;
  getVideos: jest.Mock;
  getImages: jest.Mock;
  getDocuments: jest.Mock;
  writeFileContents: jest.Mock;
  fileExists: jest.Mock;
  getPathByUri: jest.Mock;
  getReplayGain: jest.Mock;
};

const native = NativeModule as unknown as MockNative;

describe("index helpers", () => {
  beforeEach(() => {
    jest.clearAllMocks();
    (Platform as { OS: string }).OS = "android";
  });

  it("calls native file helpers on Android", async () => {
    native.writeFileContents.mockResolvedValue(true);
    native.fileExists.mockResolvedValue(true);

    await expect(writeFileContents("/tmp/note.txt", "hello")).resolves.toBe(true);
    await expect(fileExists("/tmp/note.txt")).resolves.toBe(true);

    expect(native.writeFileContents).toHaveBeenCalledWith("/tmp/note.txt", "hello");
    expect(native.fileExists).toHaveBeenCalledWith("/tmp/note.txt");
  });

  it("calls native getPathByUri on Android", async () => {
    native.getPathByUri.mockResolvedValue("/storage/emulated/0/Music/a.mp3");
    await expect(getPathByUri("content://media/external/audio/media/1")).resolves.toBe(
      "/storage/emulated/0/Music/a.mp3"
    );
    expect(native.getPathByUri).toHaveBeenCalledWith("content://media/external/audio/media/1");
  });

  it("passes filePath first and data second to writeFileContents on iOS", async () => {
    (Platform as { OS: string }).OS = "ios";
    native.writeFileContents.mockResolvedValue(true);

    await expect(writeFileContents("/tmp/note.txt", "hello")).resolves.toBe(true);

    expect(native.writeFileContents).toHaveBeenCalledWith("/tmp/note.txt", "hello");
  });

  it("reads loudness gain and resolves playback gain", async () => {
    native.getReplayGain.mockResolvedValue({
      trackGain: -5.5,
      albumGain: -4,
      trackPeak: 0.98,
      albumPeak: null,
      source: "r128",
    });

    await expect(getReplayGain("/tmp/a.flac")).resolves.toEqual({
      trackGain: -5.5,
      albumGain: -4,
      trackPeak: 0.98,
      albumPeak: null,
      source: "r128",
    });
    expect(native.getReplayGain).toHaveBeenCalledWith("/tmp/a.flac");

    await expect(getPlaybackGainDb("/tmp/a.flac", "album", 1.5)).resolves.toBe(-2.5);
    await expect(getPlaybackGainDb("/tmp/a.flac", "track", 2)).resolves.toBe(-3.5);
    await expect(getPlaybackGainDb("/tmp/a.flac", "off", 2)).resolves.toBe(2);
    expect(
      resolveReplayGainDb(
        { trackGain: -3, albumGain: null, trackPeak: null, albumPeak: null, source: "replaygain" },
        "album"
      )
    ).toBe(-3);
  });

  it("returns null when a file has no loudness gain tags", async () => {
    native.getReplayGain.mockResolvedValue({
      trackGain: null,
      albumGain: null,
      trackPeak: null,
      albumPeak: null,
      source: null,
    });

    await expect(getReplayGain("/tmp/a.flac")).resolves.toBeNull();
    await expect(getPlaybackGainDb("/tmp/a.flac")).resolves.toBe(0);
  });

  it("implements getLibrary as a batch of the four media queries", async () => {
    const audio = [{ id: "a", size: 1, duration: 2 }];
    const videos = [{ id: "v", size: 1, duration: 2 }];
    const images = [{ id: "i", size: 1 }];
    const documents = [{ id: "d", size: 1 }];

    native.getAudio.mockResolvedValue(audio);
    native.getVideos.mockResolvedValue(videos);
    native.getImages.mockResolvedValue(images);
    native.getDocuments.mockResolvedValue(documents);

    const sort = { field: SortField.Name, order: SortOrder.Ascending };
    const result = await getLibrary(sort, undefined, { limit: 10 });

    expect(native.getAudio).toHaveBeenCalledWith(sort, null, { limit: 10 });
    expect(native.getVideos).toHaveBeenCalledWith(sort, null, { limit: 10 });
    expect(native.getImages).toHaveBeenCalledWith(sort, null, { limit: 10 });
    expect(native.getDocuments).toHaveBeenCalledWith(sort, null, { limit: 10 });

    expect(result).toEqual({
      audio,
      videos,
      images,
      documents,
      totalCount: 4,
    });
  });
});
