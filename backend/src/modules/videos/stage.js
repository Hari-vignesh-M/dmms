const { db } = require('../../lib/supabase');
const { HttpError, unwrap } = require('../../lib/http');

const STAGES = ['planning', 'shoot_scheduled', 'shooting_in_progress', 'raw_footage_uploaded', 'editing_assigned', 'editing_in_progress', 'internal_review', 'client_review', 'changes_requested', 'approved', 'delivered'];
const today = () => new Date().toISOString().slice(0, 10);

/** Dates/counters that follow from entering a stage. Pure, unit-tested. */
function stageSideEffects(video, toStage) {
  const u = {};
  switch (toStage) {
    case 'raw_footage_uploaded': u.upload_date = today(); break;
    case 'editing_in_progress': if (!video.editing_start_date) u.editing_start_date = today(); break;
    case 'internal_review': u.editing_completed_date = video.editing_completed_date || today(); break;
    case 'client_review': u.client_review_date = today(); break;
    case 'changes_requested': u.revision_count = (video.revision_count || 0) + 1; u.editing_completed_date = null; break;
    case 'delivered': u.delivery_date = today(); break;
    default: break;
  }
  u.stage = toStage;
  return u;
}

/** Move a video to a stage and write the history row. */
async function applyStage(videoId, toStage, { note, userId } = {}) {
  if (!STAGES.includes(toStage)) throw new HttpError(400, 'Unknown stage');
  const video = unwrap(await db().from('videos').select('*').eq('id', videoId).maybeSingle(), 'Video not found');
  if (video.stage === toStage) return video;
  const updated = unwrap(await db().from('videos').update(stageSideEffects(video, toStage)).eq('id', videoId).select('*').single());
  unwrap(await db().from('video_status_history').insert({ video_id: videoId, from_stage: video.stage, to_stage: toStage, changed_by: userId ?? null, note: note ?? null }));
  return updated;
}

module.exports = { STAGES, stageSideEffects, applyStage };
