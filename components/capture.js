'use client';

import { useEffect, useRef, useState } from 'react';
import { Icon, Modal } from './ui.js';
import { MAX_PHOTOS, MAX_VIDEO_SECONDS } from '../lib/domain.js';

const MP4_TYPES = ['video/mp4;codecs=avc1.42E01E,mp4a.40.2', 'video/mp4;codecs=avc1', 'video/mp4'];
const recorderType = () => typeof MediaRecorder !== 'undefined' && MP4_TYPES.find(type => MediaRecorder.isTypeSupported(type));

/**
 * New photo post: take up to three photos or record one video (stops itself at two minutes) with the camera, or pick
 * files. "Next" creates today's entry with the media and opens it so you can write the caption.
 */
export function CaptureDialog({ app, onClose }) {
  const video = useRef(null);
  const stream = useRef(null);
  const recorder = useRef(null);
  const files = useRef(null);
  const [mode, setMode] = useState('photo');
  const [camera, setCamera] = useState('starting'); // starting | on | off
  const [problem, setProblem] = useState('');
  const [items, setItems] = useState([]); // { blob, url, type }
  const [recording, setRecording] = useState(0);
  const [busy, setBusy] = useState(false);
  const hasVideo = items.some(item => item.type === 'video');
  const full = hasVideo || items.length >= MAX_PHOTOS;

  const stopStream = () => { stream.current?.getTracks().forEach(track => track.stop()); stream.current = null; };
  const start = async withAudio => {
    stopStream();
    if (!navigator.mediaDevices?.getUserMedia) { setCamera('off'); setProblem('This browser has no camera access here. Choose files instead.'); return; }
    try {
      stream.current = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment', width: { ideal: 1920 }, height: { ideal: 1080 } }, audio: withAudio });
      if (video.current) { video.current.srcObject = stream.current; await video.current.play().catch(() => {}); }
      setCamera('on'); setProblem('');
    } catch (error) {
      setCamera('off');
      setProblem(error?.name === 'NotAllowedError' ? 'Camera access was blocked. Allow it in the browser’s site settings, or choose files instead.' : 'No camera is available. Choose files instead.');
    }
  };
  useEffect(() => { start(false); return () => { recorder.current?.state === 'recording' && recorder.current.stop(); stopStream(); }; }, []); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => () => items.forEach(item => URL.revokeObjectURL(item.url)), []); // eslint-disable-line react-hooks/exhaustive-deps

  const switchMode = next => { if (next === mode || recording) return; setMode(next); start(next === 'video'); };
  const add = (blob, type) => setItems(list => [...list, { blob, type, url: URL.createObjectURL(blob) }]);

  const snap = () => {
    const source = video.current;
    if (!source?.videoWidth) return;
    const canvas = document.createElement('canvas');
    canvas.width = source.videoWidth; canvas.height = source.videoHeight;
    canvas.getContext('2d').drawImage(source, 0, 0);
    canvas.toBlob(blob => blob && add(blob, 'photo'), 'image/jpeg', 0.9);
  };
  const record = () => {
    if (recorder.current?.state === 'recording') { recorder.current.stop(); return; }
    const type = recorderType();
    if (!type) { app.notify('This browser can’t record MP4 video. Choose a video file instead.', true); return; }
    const chunks = [];
    const rec = new MediaRecorder(stream.current, { mimeType: type });
    recorder.current = rec;
    const started = Date.now();
    const tick = setInterval(() => {
      const seconds = (Date.now() - started) / 1000;
      setRecording(Math.max(0.1, seconds));
      if (seconds >= MAX_VIDEO_SECONDS - 0.2 && rec.state === 'recording') rec.stop(); // two-minute limit
    }, 200);
    rec.ondataavailable = event => event.data.size && chunks.push(event.data);
    rec.onstop = () => { clearInterval(tick); setRecording(0); add(new Blob(chunks, { type: 'video/mp4' }), 'video'); };
    rec.start(1000);
    setRecording(0.1);
  };
  const pick = event => {
    const chosen = [...(event.target.files || [])];
    event.target.value = '';
    const videos = chosen.filter(file => file.type.startsWith('video/'));
    if (videos.length && (chosen.length > 1 || items.length)) { app.notify('Add one video on its own, or up to three photos.', true); return; }
    if (!videos.length && items.length + chosen.length > MAX_PHOTOS) { app.notify(`A post can have at most ${MAX_PHOTOS} photos.`, true); return; }
    chosen.forEach(file => add(file, file.type.startsWith('video/') ? 'video' : 'photo'));
  };
  const remove = index => setItems(list => { URL.revokeObjectURL(list[index].url); return list.filter((_, position) => position !== index); });
  const next = async () => {
    setBusy(true);
    try {
      stopStream();
      await app.createMediaPost(items.map(item => item.blob));
      onClose();
    } catch (error) { app.fail(error); setBusy(false); }
  };

  const seconds = Math.floor(recording), left = Math.max(0, Math.ceil(MAX_VIDEO_SECONDS - recording));
  return <Modal title="New photo post" onClose={() => { if (!busy) onClose(); }} actions={<>
    <button className="button" onClick={onClose} disabled={busy}>Cancel</button>
    <button className="button primary" onClick={next} disabled={!items.length || busy || recording > 0}>{busy ? 'Saving…' : 'Next: write a caption'}</button>
  </>}>
    <div className="segmented" role="tablist" aria-label="Capture mode">
      <button role="tab" aria-selected={mode === 'photo'} className={mode === 'photo' ? 'on' : ''} onClick={() => switchMode('photo')} disabled={recording > 0}>Photo</button>
      <button role="tab" aria-selected={mode === 'video'} className={mode === 'video' ? 'on' : ''} onClick={() => switchMode('video')} disabled={recording > 0 || items.some(item => item.type === 'photo')}>Video</button>
    </div>
    <div className={`camera ${camera}`}>
      <video ref={video} muted playsInline aria-label="Camera preview" />
      {camera !== 'on' && <p className="camera-note">{camera === 'starting' ? 'Starting the camera…' : problem}</p>}
      {recording > 0 && <span className="rec-badge" role="status"><i /> {Math.floor(seconds / 60)}:{String(seconds % 60).padStart(2, '0')} · {left}s left</span>}
    </div>
    <div className="row capture-actions">
      {mode === 'photo'
        ? <button className="button primary shutter" onClick={snap} disabled={camera !== 'on' || full} aria-label="Take photo"><Icon name="camera" /> Take photo</button>
        : <button className={`button shutter ${recording ? 'danger' : 'primary'}`} onClick={record} disabled={camera !== 'on' || (!recording && full)}>{recording ? 'Stop' : <><Icon name="record" /> Record</>}</button>}
      <button className="button" onClick={() => files.current?.click()} disabled={full || recording > 0}><Icon name="image" /> Choose files</button>
      <input ref={files} type="file" accept="image/jpeg,image/png,image/webp,image/gif,video/mp4,video/quicktime" capture="environment" multiple hidden onChange={pick} />
    </div>
    <small>Up to {MAX_PHOTOS} photos, or one video of up to 2 minutes (recording stops by itself).</small>
    {items.length > 0 && <div className="capture-tray">
      {items.map((item, index) => <figure key={item.url} className="tray-item">
        {item.type === 'photo' ? <img src={item.url} alt={`Photo ${index + 1}`} /> : <video src={item.url} muted playsInline controls />}
        <button className="icon-button media-remove" aria-label="Remove" onClick={() => remove(index)}><Icon name="close" /></button>
      </figure>)}
    </div>}
  </Modal>;
}
