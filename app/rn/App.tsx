/**
 * R1 host. React Native owns the platform side: the conversation loop, private
 * voice, permissions, settings and the LAN-only orchestrator link. The cat (its
 * look and every phase-1 reflex) is the embedded Flutter view, R1FaceView.
 */
import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  AppState,
  KeyboardAvoidingView,
  Linking,
  PermissionsAndroid,
  Pressable,
  StatusBar,
  StyleSheet,
  Text,
  TextInput,
  View,
} from 'react-native';
import { Conversation } from './src/conversation';
import { IDLE_HINT, SETUP_HINT, sttBlocker } from './src/messages';
import {
  codeOf,
  Face,
  Net,
  onFaceEvent,
  R1FaceView,
  Settings,
  SettingsStore,
  Voice,
  VoiceStatus,
} from './src/native';
import { SettingsSheet } from './src/SettingsSheet';

export default function App() {
  const [caption, setCaption] = useState(IDLE_HINT);
  const [micOn, setMicOn] = useState(false);
  const [text, setText] = useState('');
  const [settings, setSettings] = useState<Settings | null>(null);
  const [voice, setVoice] = useState<VoiceStatus | null>(null);
  const [sheetOpen, setSheetOpen] = useState(false);
  const [micBlockedForever, setMicBlockedForever] = useState(false);
  const settingsRef = useRef<Settings | null>(null);
  settingsRef.current = settings;

  const convo = useMemo(
    () =>
      new Conversation(
        { setMood: (m, t) => Face.setMood(m, t) },
        {
          listen: () => Voice.listen(),
          stopListening: () => Voice.stopListening(),
          speak: s => Voice.speak(s),
          stopSpeaking: () => Voice.stopSpeaking(),
        },
        { send: (id, p) => Net.chat(id, p), cancel: id => Net.cancel(id) },
        { caption: setCaption, micOn: setMicOn, needsSetup: () => setSheetOpen(true) },
      ),
    [],
  );

  const refreshVoice = useCallback(async () => {
    try {
      const v = await Voice.status();
      setVoice(v);
      convo.canSpeak = v.tts === 'ok';
      return v;
    } catch {
      return null;
    }
  }, [convo]);

  // Start-up: settings (incl. one-time import from the Capacitor app) and voice capabilities.
  useEffect(() => {
    (async () => {
      const s = await SettingsStore.load();
      setSettings(s);
      Face.configure(s.fast);
      if (!s.brain) {
        setCaption(SETUP_HINT);
        setSheetOpen(true);
      } else if (!s.trusted) {
        setCaption('⚠️ the saved orchestrator is not on your local network. Check ⚙');
        setSheetOpen(true);
      }
      await refreshVoice();
    })();
  }, [refreshVoice]);

  // One tap on the face while R1 is busy ends the conversation (the face settles itself first).
  useEffect(() => onFaceEvent(e => e.type === 'interrupt' && convo.quiet('tap')), [convo]);

  // Leaving the app closes the mic and silences R1. Nothing resumes on its own.
  useEffect(() => {
    const sub = AppState.addEventListener('change', st => {
      if (st !== 'active') convo.quiet('background');
      else refreshVoice();
    });
    return () => sub.remove();
  }, [convo, refreshVoice]);

  const onMic = useCallback(async () => {
    if (convo.listening) return convo.quiet('mic');
    if (!settingsRef.current?.brain) {
      setCaption(SETUP_HINT);
      return setSheetOpen(true);
    }
    const v = voice ?? (await refreshVoice());
    const blocked = v ? sttBlocker(v.stt) : 'private voice is unavailable. You can type instead';
    if (blocked) return setCaption(blocked);
    const r = await PermissionsAndroid.request(PermissionsAndroid.PERMISSIONS.RECORD_AUDIO, {
      title: 'Let R1 hear you?',
      message: 'R1 listens only after you tap 🎤, and speech is recognised on this phone.',
      buttonPositive: 'Allow',
      buttonNegative: 'Not now',
    });
    if (r === PermissionsAndroid.RESULTS.GRANTED) {
      setMicBlockedForever(false);
      return convo.startHandsFree();
    }
    if (r === PermissionsAndroid.RESULTS.NEVER_ASK_AGAIN) {
      setMicBlockedForever(true);
      return setCaption('🎤 the mic is off for R1. Allow it in Android settings, or type instead');
    }
    setCaption('🎤 no mic, no problem. You can type instead');
  }, [convo, voice, refreshVoice]);

  const onSend = useCallback(() => {
    const t = text.trim();
    if (!t) return;
    setText('');
    void convo.say(t);
  }, [convo, text]);

  const openSheet = useCallback(() => {
    convo.quiet('settings');
    setSheetOpen(true);
  }, [convo]);

  return (
    <KeyboardAvoidingView style={styles.root} behavior="padding">
      <StatusBar hidden />
      <View style={styles.stage}>
        <R1FaceView style={StyleSheet.absoluteFill} />
        <View style={styles.captionWrap} pointerEvents="none">
          <Text style={styles.caption} numberOfLines={3}>
            {caption}
          </Text>
        </View>
        {micBlockedForever && (
          <Pressable style={styles.permLink} onPress={() => Linking.openSettings()}>
            <Text style={styles.permLinkText}>open Android settings</Text>
          </Pressable>
        )}
        <Pressable style={styles.gear} onPress={openSheet} accessibilityLabel="Settings" hitSlop={8}>
          <Text style={styles.gearText}>⚙</Text>
        </Pressable>
      </View>
      <View style={styles.bar}>
        <Pressable
          style={[styles.btn, styles.mic, micOn && styles.micOn]}
          onPress={onMic}
          accessibilityLabel={micOn ? 'Stop listening' : 'Talk to R1'}>
          <Text style={[styles.btnText, micOn && styles.micOnText]}>🎤</Text>
        </Pressable>
        <TextInput
          style={styles.input}
          value={text}
          onChangeText={setText}
          onSubmitEditing={onSend}
          placeholder="…or type to R1"
          placeholderTextColor="#e8eef560"
          returnKeyType="send"
          autoCorrect={false}
        />
        <Pressable style={[styles.btn, styles.send]} onPress={onSend} disabled={!text.trim()}>
          <Text style={styles.sendText}>Send</Text>
        </Pressable>
      </View>
      {sheetOpen && settings && (
        <SettingsSheet
          settings={settings}
          voice={voice}
          onClose={() => setSheetOpen(false)}
          onSaved={s => {
            setSettings(s);
            Face.configure(s.fast);
            setCaption(IDLE_HINT);
            setSheetOpen(false);
          }}
          onRefreshVoice={refreshVoice}
          testConnection={async () => {
            try {
              await Net.health('health');
              return 'ok';
            } catch (e) {
              return codeOf(e);
            }
          }}
        />
      )}
    </KeyboardAvoidingView>
  );
}

const EYE = '#5ad1ff';
const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: '#0a0a0f' },
  stage: { flex: 1 },
  captionWrap: { position: 'absolute', left: 24, right: 24, bottom: 10, alignItems: 'center' },
  caption: { color: '#e8eef5', fontSize: 17, lineHeight: 24, opacity: 0.92, textAlign: 'center', maxWidth: 640 },
  gear: {
    position: 'absolute', top: 10, right: 14, width: 40, height: 40, borderRadius: 20,
    backgroundColor: '#ffffff12', alignItems: 'center', justifyContent: 'center', opacity: 0.55,
  },
  gearText: { color: '#e8eef5', fontSize: 18 },
  permLink: { position: 'absolute', top: 14, left: 14 },
  permLinkText: { color: EYE, fontSize: 14, textDecorationLine: 'underline' },
  bar: {
    flexDirection: 'row', gap: 10, paddingHorizontal: 16, paddingTop: 10, paddingBottom: 12,
    borderTopWidth: 1, borderTopColor: '#ffffff14', backgroundColor: '#ffffff08',
  },
  btn: { borderRadius: 14, paddingHorizontal: 18, alignItems: 'center', justifyContent: 'center', minHeight: 46 },
  btnText: { fontSize: 18, color: EYE },
  mic: { backgroundColor: '#ffffff14', minWidth: 56 },
  micOn: { backgroundColor: '#ff6b6b' },
  micOnText: { color: '#190404' },
  input: {
    flex: 1, fontSize: 16, paddingHorizontal: 16, paddingVertical: 10, borderRadius: 14,
    borderWidth: 1, borderColor: '#ffffff1f', backgroundColor: '#0f0f17', color: '#e8eef5',
  },
  send: { backgroundColor: EYE },
  sendText: { color: '#04121b', fontWeight: '600', fontSize: 16 },
});
