import Foundation

public struct CallDevice: Decodable, Sendable, Equatable, Hashable, Identifiable {
  public let id: String
  public let label: String
}

public struct CallDevices: Decodable, Sendable, Equatable {
  public let audio: [CallDevice]
  public let video: [CallDevice]
  public let speaker: [CallDevice]

  public static let none = CallDevices(audio: [], video: [], speaker: [])
}

public struct CurrentDevices: Decodable, Sendable, Equatable {
  public let audio: String?
  public let video: String?
  public let speaker: String?
}

public struct CallSnapshot: Decodable, Sendable, Equatable {
  public let peerId: String
  public let name: String
  public let roomState: String
  public let audioOn: Bool
  public let videoOn: Bool
  public let sharing: Bool
  public let audioPermission: String
  public let videoPermission: String
  public let sharePermission: String
  public let canRecord: Bool
  public let recording: String
  public let stage: String
  public let people: Double
  public let startedAt: Double?
  public let displayCapture: Bool
  public let devices: CallDevices
  public let current: CurrentDevices
  public let audioAccess: String?
  public let videoAccess: String?

  public func can(_ device: MediaDevice) -> Bool {
    device == .microphone ? canAudio : canVideo
  }

  public func isOn(_ device: MediaDevice) -> Bool {
    device == .microphone ? audioOn : videoOn
  }

  public func pageAccess(_ device: MediaDevice) -> String? {
    device == .microphone ? audioAccess : videoAccess
  }

  public var joined: Bool { roomState == "joined" }
  public var waitlisted: Bool { roomState == "waitlisted" }
  public var onStage: Bool { stage == "ON_STAGE" }
  public var listenOnly: Bool { audioPermission == "NOT_ALLOWED" }
  public var needsStage: Bool { audioPermission == "CAN_REQUEST" }
  public var canAudio: Bool { Self.allowed(audioPermission, onStage: onStage) }
  public var canVideo: Bool { Self.allowed(videoPermission, onStage: onStage) }
  public var canShare: Bool { displayCapture && Self.allowed(sharePermission, onStage: onStage) }
  public var isRecording: Bool { recording == "RECORDING" || recording == "STARTING" }
  public var started: Date? { startedAt.map { Date(timeIntervalSince1970: $0 / 1000) } }

  static func allowed(_ permission: String, onStage: Bool) -> Bool {
    permission == "ALLOWED" || (permission == "CAN_REQUEST" && onStage)
  }
}

public enum StageAction: String, Sendable {
  case requestAccess, cancelRequestAccess, join, leave

  public static func next(for status: String) -> (label: String, action: StageAction)? {
    switch status {
    case "OFF_STAGE": ("Ask to speak", .requestAccess)
    case "REQUESTED_TO_JOIN_STAGE": ("Cancel request", .cancelRequestAccess)
    case "ACCEPTED_TO_JOIN_STAGE": ("Join the stage", .join)
    case "ON_STAGE": ("Leave the stage", .leave)
    default: nil
    }
  }
}

public enum CallCommand: Equatable, Sendable {
  case join
  case leave
  case audio(Bool)
  case video(Bool)
  case share(Bool)
  case record(Bool)
  case stage(StageAction)
  case device(kind: String, id: String)

  public static func turn(_ device: MediaDevice, on: Bool) -> CallCommand {
    device == .microphone ? .audio(on) : .video(on)
  }

  private var payload: [String: String] {
    switch self {
    case .join: ["name": "join"]
    case .leave: ["name": "leave"]
    case .audio(let on): ["name": "audio", "value": on ? "on" : "off"]
    case .video(let on): ["name": "video", "value": on ? "on" : "off"]
    case .share(let on): ["name": "share", "value": on ? "on" : "off"]
    case .record(let on): ["name": "record", "value": on ? "on" : "off"]
    case .stage(let action): ["name": "stage", "value": action.rawValue]
    case .device(let kind, let id): ["name": "device", "kind": kind, "value": id]
    }
  }

  public var script: String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let json = (try? encoder.encode(payload)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    return "window.meetingsCall.run(\(json));"
  }
}

public struct CallSetup: Encodable, Sendable, Equatable {
  public let token: String
  public let kind: MeetingKind

  public init(token: String, kind: MeetingKind) {
    self.token = token
    self.kind = kind
  }
}

public struct CallEnding: Equatable, Sendable {
  public let title: String
  public let description: String
}

public enum CallPage {
  public static let baseURL = URL(string: "http://127.0.0.1:\(LoopbackListener.port)/call")!
  public static let messageHandler = "meetings"
  public static let uiKitVersion = "2.0.3"
  public static let coreVersion = "2.0.4"

  public enum Message: Equatable, Sendable {
    case state(CallSnapshot)
    case transcript(String)
    case left(peerId: String, state: String)
    case notice(String)
    case failed(String)
  }

  public static func message(from body: Any) -> Message? {
    guard let message = body as? [String: Any], let type = message["type"] as? String else {
      return nil
    }
    switch type {
    case "state":
      guard let data = try? JSONSerialization.data(withJSONObject: message),
        let snapshot = try? JSONDecoder().decode(CallSnapshot.self, from: data)
      else { return nil }
      return .state(snapshot)
    case "transcript":
      return (message["text"] as? String).map { .transcript($0) }
    case "left":
      guard let peerId = message["peerId"] as? String else { return nil }
      return .left(peerId: peerId, state: message["state"] as? String ?? "left")
    case "notice":
      return (message["message"] as? String).map { .notice($0) }
    case "error":
      return .failed(message["message"] as? String ?? "The call failed.")
    default:
      return nil
    }
  }

  public static func ending(_ state: String) -> CallEnding {
    switch state {
    case "ended": CallEnding(title: "The call ended", description: "The host ended it for everyone.")
    case "kicked":
      CallEnding(
        title: "You were removed from the call",
        description: "A host removed you, or you switched to another device.")
    case "rejected":
      CallEnding(title: "You weren't let in", description: "A host declined your request to join.")
    case "failed":
      CallEnding(title: "Couldn't connect to the call", description: "Check your network, then try again.")
    default:
      CallEnding(title: "You left the call", description: "The call is still going if others are in it.")
    }
  }

  public static func setupScript(_ setup: CallSetup) -> String {
    let json = (try? JSONEncoder().encode(setup)).flatMap { String(data: $0, encoding: .utf8) }
    return "window.meetingsCall = \(json ?? "{}");"
  }

  public static let html = """
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Call</title>
    <style>
    html, body { margin: 0; height: 100%; overflow: hidden; background: #0b0b0c; color-scheme: dark; }
    #stage { position: fixed; inset: 0; display: grid; place-items: center; }
    #stage > rtk-grid, #stage > rtk-participant-tile { width: 100%; height: 100%; }
    #stage > rtk-participant-tile { border-radius: 0; }
    </style>
    <script type="module">
    import { defineCustomElements } from "https://cdn.jsdelivr.net/npm/@cloudflare/realtimekit-ui@\(uiKitVersion)/loader/index.es2017.js";
    defineCustomElements();
    </script>
    <script src="https://cdn.jsdelivr.net/npm/@cloudflare/realtimekit@\(coreVersion)/dist/browser.js"></script>
    </head>
    <body>
    <div id="stage"></div>
    <rtk-participants-audio id="audio"></rtk-participants-audio>
    <rtk-notifications id="notifications"></rtk-notifications>
    <script>
    (() => {
      const post = (message) => window.webkit?.messageHandlers?.\(messageHandler)?.postMessage(message);
      const setup = window.meetingsCall ?? {};
      const stage = document.getElementById("stage");
      let meeting = null;
      let view = "";
      let queued = false;
      let devices = { audio: [], video: [], speaker: [] };

      if (!window.isSecureContext) {
        post({ type: "error", message: "This window can't use your camera or microphone." });
        return;
      }

      const listed = (list) => list.map((device) => ({ id: device.deviceId, label: device.label || "Default" }));
      const id = (device) => device?.deviceId ?? null;

      const snapshot = () => {
        const self = meeting.self;
        const current = self.getCurrentDevices?.() ?? {};
        const started = meeting.meta?.meetingStartedTimestamp;
        return {
          type: "state",
          peerId: self.id,
          name: self.name ?? "",
          roomState: self.roomState ?? "init",
          audioOn: Boolean(self.audioEnabled),
          videoOn: Boolean(self.videoEnabled),
          sharing: Boolean(self.screenShareEnabled),
          audioPermission: self.permissions?.canProduceAudio ?? "NOT_ALLOWED",
          videoPermission: self.permissions?.canProduceVideo ?? "NOT_ALLOWED",
          sharePermission: self.permissions?.canProduceScreenshare ?? "NOT_ALLOWED",
          canRecord: Boolean(self.permissions?.canRecord),
          recording: meeting.recording?.recordingState ?? "IDLE",
          stage: meeting.stage?.status ?? "ON_STAGE",
          people: (meeting.participants?.joined?.size ?? 0) + 1,
          startedAt: started ? new Date(started).getTime() : null,
          displayCapture: typeof navigator.mediaDevices?.getDisplayMedia === "function",
          devices,
          current: { audio: id(current.audio), video: id(current.video), speaker: id(current.speaker) },
          audioAccess: self.mediaPermissions?.audio ?? null,
          videoAccess: self.mediaPermissions?.video ?? null,
        };
      };

      const sync = () => {
        if (queued || !meeting) return;
        queued = true;
        queueMicrotask(() => {
          queued = false;
          post(snapshot());
        });
      };

      const refreshDevices = async () => {
        if (!meeting) return;
        const [audio, video, speaker] = await Promise.all([
          meeting.self.getAudioDevices().catch(() => []),
          meeting.self.getVideoDevices().catch(() => []),
          meeting.self.getSpeakerDevices().catch(() => []),
        ]);
        devices = { audio: listed(audio), video: listed(video), speaker: listed(speaker) };
        sync();
      };

      const show = (next) => {
        if (view === next) return;
        view = next;
        stage.replaceChildren();
        if (next === "lobby" && setup.kind !== "audioRoom") {
          const tile = document.createElement("rtk-participant-tile");
          tile.meeting = meeting;
          tile.participant = meeting.self;
          stage.append(tile);
        }
        if (next === "lobby" && setup.kind === "audioRoom") {
          const avatar = document.createElement("rtk-avatar");
          avatar.participant = meeting.self;
          avatar.size = "lg";
          stage.append(avatar);
        }
        if (next === "room") {
          const grid = document.createElement("rtk-grid");
          grid.meeting = meeting;
          stage.append(grid);
        }
      };

      const shareLayout = () => {
        const active = meeting.self.screenShareEnabled
          || meeting.participants.joined.toArray().some((p) => p.screenShareEnabled);
        stage.firstElementChild?.dispatchEvent(new CustomEvent("rtkStateUpdate", {
          detail: { activeScreenShare: active }, bubbles: true, composed: true,
        }));
        sync();
      };

      const toggle = (on, enable, disable) => (on ? enable() : disable());

      const commands = {
        join: () => meeting.join(),
        leave: () => meeting.leaveRoom(),
        audio: ({ value }) => toggle(value === "on", () => meeting.self.enableAudio(), () => meeting.self.disableAudio()),
        video: ({ value }) => toggle(value === "on", () => meeting.self.enableVideo(), () => meeting.self.disableVideo()),
        share: ({ value }) => toggle(value === "on", () => meeting.self.enableScreenShare(), () => meeting.self.disableScreenShare()),
        record: ({ value }) => toggle(value === "on", () => meeting.recording.start(), () => meeting.recording.stop()),
        stage: ({ value }) => meeting.stage[value]?.(),
        device: async ({ kind, value }) => {
          const list = kind === "audio" ? await meeting.self.getAudioDevices()
            : kind === "video" ? await meeting.self.getVideoDevices()
            : await meeting.self.getSpeakerDevices();
          const device = list.find((d) => d.deviceId === value);
          if (device) await meeting.self.setDevice(device);
        },
      };

      const failures = {
        join: "Couldn't join the call. Check your network, then try again.",
        share: "Couldn't share your screen. Open the meeting in your browser to share.",
        record: "Couldn't change the recording.",
        device: "Couldn't switch to that device.",
      };

      setup.run = (command) => {
        if (!meeting) return;
        Promise.resolve()
          .then(() => commands[command.name]?.(command))
          .catch((error) => post({ type: "notice", message: failures[command.name] ?? String(error?.message ?? error) }))
          .finally(sync);
      };
      window.meetingsCall = setup;

      RealtimeKitClient.init({ authToken: setup.token, defaults: { audio: false, video: false } })
        .then((created) => {
          meeting = created;
          document.getElementById("audio").meeting = meeting;
          document.getElementById("notifications").meeting = meeting;
          const self = meeting.self;
          const peerId = self.id;
          show("lobby");
          for (const event of ["audioUpdate", "videoUpdate", "mediaPermissionError", "permissionsUpdate", "waitlisted"]) {
            self.on(event, sync);
          }
          for (const event of ["deviceUpdate", "deviceListUpdate", "mediaPermissionUpdate"]) self.on(event, refreshDevices);
          self.on("screenShareUpdate", shareLayout);
          meeting.participants.joined.on("screenShareUpdate", shareLayout);
          meeting.participants.joined.on("participantJoined", sync);
          meeting.participants.joined.on("participantLeft", sync);
          meeting.recording?.on("recordingUpdate", sync);
          meeting.stage?.on("stageStatusUpdate", sync);
          meeting.meta?.on("meetingStartTimeUpdate", sync);
          self.on("roomJoined", () => {
            show("room");
            sync();
          });
          self.on("roomLeft", ({ state }) => {
            sync();
            if (state === "disconnected") return;
            show("");
            post({ type: "left", peerId, state });
          });
          meeting.ai?.on("transcript", (line) => {
            const text = String(line?.transcript ?? "").trim().slice(0, 2000);
            if (line?.isPartialTranscript || line?.peerId !== peerId || !text) return;
            post({ type: "transcript", text });
          });
          setInterval(sync, 1000);
          refreshDevices();
        })
        .catch((error) => post({ type: "error", message: String(error?.message ?? error) }));
    })();
    </script>
    </body>
    </html>
    """
}
