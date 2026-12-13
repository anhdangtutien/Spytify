import { useRef, useState } from 'react';
import type { VoiceParticipant } from '../../types';

/**
 * Voice-call participants for the active channel plus a ref that always points
 * at the latest list (used by realtime callbacks that cannot rely on closures).
 */
export function useVoiceParticipants(): {
  voiceParticipants: VoiceParticipant[];
  setVoiceParticipants: React.Dispatch<React.SetStateAction<VoiceParticipant[]>>;
  voiceParticipantsRef: React.MutableRefObject<VoiceParticipant[]>;
} {
  const [voiceParticipants, setVoiceParticipants] = useState<VoiceParticipant[]>([]);
  const voiceParticipantsRef = useRef<VoiceParticipant[]>([]);
  voiceParticipantsRef.current = voiceParticipants;

  return { voiceParticipants, setVoiceParticipants, voiceParticipantsRef };
}