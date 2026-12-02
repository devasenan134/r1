/**
 * ⚙ Settings: where R1 finds its orchestrator, and what private voice this
 * phone can do. The saved token is never shown or read back; it can only be
 * replaced or forgotten.
 */
import React, { useState } from 'react';
import { Modal, Pressable, ScrollView, StyleSheet, Switch, Text, TextInput, View } from 'react-native';
import { chatError, sttBlocker } from './messages';
import { codeOf, Settings, SettingsStore, Voice, VoiceStatus } from './native';
import { checkOrchestratorUrl } from './trust';

const TRUST_HELP: Record<string, string> = {
  'not-set': 'Enter the address of the orchestrator on your laptop.',
  'not-a-url': 'That doesn’t look like an address. Try http://192.168.1.20:8000',
  scheme: 'Use an http:// or https:// address.',
  query: 'Leave out ? and # parts.',
  userinfo: 'Put the token in the token field, not in the address.',
  'no-host': 'The address is missing a host.',
  'not-local':
    'R1 only talks to an orchestrator on your local network: a private IP (192.168.x.x, 10.x.x.x), localhost, or a .local/.lan name.',
};

type Props = {
  settings: Settings;
  voice: VoiceStatus | null;
  onClose(): void;
  onSaved(s: Settings): void;
  onRefreshVoice(): Promise<VoiceStatus | null>;
  testConnection(): Promise<string>;
};

export function SettingsSheet({ settings, voice, onClose, onSaved, onRefreshVoice, testConnection }: Props) {
  const [brain, setBrain] = useState(settings.brain);
  const [token, setToken] = useState('');
  const [forgetToken, setForgetToken] = useState(false);
  const [fast, setFast] = useState(settings.fast > 1);
  const [note, setNote] = useState<string | null>(
    settings.legacy === 'imported' && settings.brain ? 'Imported from the previous R1 app.' : null,
  );
  const [busy, setBusy] = useState(false);

  const verdict = checkOrchestratorUrl(brain);
  const urlHelp = !verdict.ok && brain.trim() ? TRUST_HELP[verdict.reason] ?? TRUST_HELP['not-local'] : null;

  async function save() {
    if (!verdict.ok) return setNote(TRUST_HELP[verdict.reason] ?? TRUST_HELP['not-local']);
    setBusy(true);
    try {
      const tok = forgetToken ? '' : token.trim() ? token.trim() : null; // null = keep the saved one
      const s = await SettingsStore.save(verdict.base, tok, fast ? 20 : 1);
      setToken('');
      onSaved(s);
    } catch (e) {
      setNote(codeOf(e) === 'untrusted' ? TRUST_HELP['not-local'] : 'Could not save settings.');
    } finally {
      setBusy(false);
    }
  }

  async function test() {
    if (!verdict.ok || verdict.base !== settings.brain) return setNote('Save the address first, then test it.');
    setBusy(true);
    const r = await testConnection();
    setBusy(false);
    setNote(r === 'ok' ? 'The orchestrator answered ✓' : chatError(r));
  }

  async function getModel() {
    try {
      await Voice.downloadSpeechModel();
      setNote('Android is fetching the on-device English model. Check back in a minute.');
    } catch {
      setNote('Android could not start the download.');
    }
    setTimeout(() => void onRefreshVoice(), 4000);
  }

  const stt = voice ? sttBlocker(voice.stt) : null;
  return (
    <Modal transparent animationType="fade" onRequestClose={onClose} supportedOrientations={['landscape']}>
      <View style={s.scrim}>
        <ScrollView style={s.card} contentContainerStyle={s.cardBody} keyboardShouldPersistTaps="handled">
          <Text style={s.h2}>R1 settings</Text>

          <Text style={s.label}>Orchestrator URL</Text>
          <TextInput
            style={s.input}
            value={brain}
            onChangeText={setBrain}
            placeholder="http://192.168.1.20:8000"
            placeholderTextColor="#e8eef550"
            autoCapitalize="none"
            autoCorrect={false}
            keyboardType="url"
          />
          {urlHelp && <Text style={s.warn}>{urlHelp}</Text>}

          <Text style={s.label}>App token</Text>
          <TextInput
            style={s.input}
            value={token}
            onChangeText={t => {
              setToken(t);
              setForgetToken(false);
            }}
            placeholder={settings.hasToken && !forgetToken ? 'saved (leave blank to keep it)' : '(if your orchestrator requires one)'}
            placeholderTextColor="#e8eef550"
            autoCapitalize="none"
            autoCorrect={false}
            secureTextEntry
          />
          {settings.hasToken && (
            <Pressable onPress={() => { setForgetToken(!forgetToken); setToken(''); }}>
              <Text style={s.link}>{forgetToken ? 'keep the saved token' : 'forget the saved token'}</Text>
            </Pressable>
          )}

          <View style={s.row}>
            <Text style={s.rowText}>Test clock (idle clocks 20× faster, shows state)</Text>
            <Switch value={fast} onValueChange={setFast} />
          </View>

          <Text style={s.label}>Private voice on this phone</Text>
          <Text style={s.status}>
            Listening: {voice ? (stt ? stt : 'on-device recognizer ✓') : 'checking…'}
          </Text>
          <Text style={s.status}>
            Speaking:{' '}
            {voice
              ? voice.tts === 'ok'
                ? 'offline voice ✓'
                : 'no offline voice installed. R1 will show captions only'
              : 'checking…'}
          </Text>
          {voice?.stt === 'downloadable' && (
            <Pressable onPress={getModel}>
              <Text style={s.link}>get the on-device English model</Text>
            </Pressable>
          )}

          {note && <Text style={s.note}>{note}</Text>}

          <View style={s.actions}>
            <Pressable style={[s.btn, s.ghost]} onPress={test} disabled={busy}>
              <Text style={s.ghostText}>Test</Text>
            </Pressable>
            <View style={s.spacer} />
            <Pressable style={[s.btn, s.ghost]} onPress={onClose}>
              <Text style={s.ghostText}>Cancel</Text>
            </Pressable>
            <Pressable style={[s.btn, s.primary]} onPress={save} disabled={busy}>
              <Text style={s.primaryText}>Save</Text>
            </Pressable>
          </View>
          <Text style={s.small}>Stored on this phone only, never backed up.</Text>
        </ScrollView>
      </View>
    </Modal>
  );
}

const s = StyleSheet.create({
  scrim: { flex: 1, backgroundColor: '#000a', alignItems: 'center', justifyContent: 'center', padding: 16 },
  card: { width: '100%', maxWidth: 520, backgroundColor: '#14141c', borderRadius: 18, borderWidth: 1, borderColor: '#ffffff1f' },
  cardBody: { padding: 20 },
  h2: { color: '#e8eef5', fontSize: 19, fontWeight: '600', marginBottom: 4 },
  label: { color: '#e8eef5', opacity: 0.8, fontSize: 13, marginTop: 14, marginBottom: 6 },
  input: {
    fontSize: 16, paddingHorizontal: 13, paddingVertical: 9, borderRadius: 12, borderWidth: 1,
    borderColor: '#ffffff1f', backgroundColor: '#0f0f17', color: '#e8eef5',
  },
  warn: { color: '#ffb38a', fontSize: 12.5, marginTop: 6 },
  link: { color: '#5ad1ff', fontSize: 13, marginTop: 8, textDecorationLine: 'underline' },
  row: { flexDirection: 'row', alignItems: 'center', marginTop: 14 },
  rowText: { flex: 1, color: '#e8eef5', opacity: 0.8, fontSize: 13 },
  status: { color: '#e8eef5', fontSize: 13.5, opacity: 0.9, marginTop: 2 },
  note: { color: '#8fe3ff', fontSize: 13, marginTop: 12 },
  actions: { flexDirection: 'row', gap: 10, marginTop: 18, alignItems: 'center' },
  spacer: { flex: 1 },
  btn: { borderRadius: 14, paddingHorizontal: 18, paddingVertical: 11 },
  ghost: { backgroundColor: '#ffffff14' },
  ghostText: { color: '#e8eef5', fontSize: 15 },
  primary: { backgroundColor: '#5ad1ff' },
  primaryText: { color: '#04121b', fontWeight: '600', fontSize: 15 },
  small: { color: '#e8eef5', opacity: 0.5, fontSize: 12, textAlign: 'center', marginTop: 14 },
});
