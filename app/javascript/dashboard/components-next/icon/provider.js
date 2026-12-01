import {
  INBOX_TYPES,
  TWILIO_CHANNEL_MEDIUM,
  isVoiceCallEnabled,
  getInboxVoiceIcon,
} from 'dashboard/helper/inbox';
import { computed } from 'vue';

const channelTypeIconMap = {
  'Channel::Api': 'i-woot-api',
  'Channel::Email': 'i-woot-mail',
  'Channel::FacebookPage': 'i-woot-messenger',
  'Channel::Line': 'i-woot-line',
  'Channel::Sms': 'i-woot-sms',
  'Channel::Telegram': 'i-woot-telegram',
  'Channel::TwilioSms': 'i-woot-sms',
  'Channel::TwitterProfile': 'i-woot-x',
  'Channel::WebWidget': 'i-woot-website',
  'Channel::Whatsapp': 'i-woot-whatsapp',
  'Channel::Instagram': 'i-woot-instagram',
  'Channel::Tiktok': 'i-woot-tiktok',
};

const providerIconMap = {
  microsoft: 'i-woot-outlook',
  google: 'i-woot-gmail',
};

// Full-color brand icons. Most come from the `logos` Iconify set; Instagram,
// Outlook and Line use custom `woot` glyphs since the `logos` versions are
// monochrome or missing. Channels not listed here have no brand variant and
// callers should fall back to the monochrome glyph via useChannelIcon.
const channelTypeBrandIconMap = {
  'Channel::FacebookPage': 'i-logos-messenger',
  'Channel::Line': 'i-woot-line-color',
  'Channel::Telegram': 'i-logos-telegram',
  'Channel::Whatsapp': 'i-logos-whatsapp-icon',
  'Channel::Instagram': 'i-woot-instagram-color',
  'Channel::Tiktok': 'i-logos-tiktok-icon',
};

const providerBrandIconMap = {
  microsoft: 'i-woot-outlook-color',
  google: 'i-logos-google-gmail',
};

const resolveInbox = inbox => inbox?.value ?? inbox;

// API mirror inboxes in staging retain their actual API transport, but show
// the branding of the source network. Match exact names; do not infer from IDs.
const simulatedBrandIcon = inbox => {
  if ((inbox?.channel_type || inbox?.channelType) !== INBOX_TYPES.API)
    return null;
  const name = inbox?.name || '';
  if (name === 'WA Alejandro' || name === 'WA Julian')
    return 'i-logos-whatsapp-icon';
  if (
    name === 'Instagram DM – irlandes.oficial (staging)' ||
    name === 'Comentarios Instagram – irlandes.oficial'
  )
    return 'i-woot-instagram-color';
  if (name === 'Facebook Messenger – Irlandes_ok (staging)')
    return 'i-logos-messenger';
  if (name === 'Comentarios Facebook – Irlandes_ok') return 'i-logos-facebook';
  return null;
};

// Irlandes comments API inbox: present the Instagram identity, not the API glyph.
// This is intentionally restricted to inbox 12; other API inboxes keep their icon.
const isInstagramCommentInbox = inbox =>
  Number(inbox?.id) === 12 &&
  (inbox?.channel_type || inbox?.channelType) === INBOX_TYPES.API;

// Facebook comments are imported into a separate API inbox, not Messenger.
// Use its Facebook icon only for inbox 15.
const isFacebookCommentInbox = inbox =>
  Number(inbox?.id) === 15 &&
  (inbox?.channel_type || inbox?.channelType) === INBOX_TYPES.API;

export function useChannelIcon(inbox) {
  const channelIcon = computed(() => {
    const inboxDetails = resolveInbox(inbox);
    const type = inboxDetails.channel_type;
    let icon = simulatedBrandIcon(inboxDetails);
    if (!icon) {
      if (isInstagramCommentInbox(inboxDetails)) icon = 'i-woot-instagram';
      else if (isFacebookCommentInbox(inboxDetails)) icon = 'i-logos-facebook';
      else icon = channelTypeIconMap[type];
    }

    if (type === INBOX_TYPES.EMAIL && inboxDetails.provider) {
      if (Object.keys(providerIconMap).includes(inboxDetails.provider)) {
        icon = providerIconMap[inboxDetails.provider];
      }
    }

    // Special case for Twilio whatsapp
    if (
      type === INBOX_TYPES.TWILIO &&
      inboxDetails.medium === TWILIO_CHANNEL_MEDIUM.WHATSAPP
    ) {
      icon = 'i-woot-whatsapp';
    }

    // Voice-enabled inboxes use the combined channel + voice-wave badge glyph.
    if (isVoiceCallEnabled(inboxDetails)) {
      icon = getInboxVoiceIcon(type, inboxDetails.medium);
    }

    return icon ?? 'i-ri-global-fill';
  });

  return channelIcon;
}

export function useChannelBrandIcon(inbox) {
  return computed(() => {
    const inboxDetails = resolveInbox(inbox);
    const type = inboxDetails.channel_type;
    let icon = simulatedBrandIcon(inboxDetails);
    if (!icon) {
      if (isInstagramCommentInbox(inboxDetails))
        icon = 'i-woot-instagram-color';
      else if (isFacebookCommentInbox(inboxDetails)) icon = 'i-logos-facebook';
      else icon = channelTypeBrandIconMap[type];
    }

    if (type === INBOX_TYPES.EMAIL && inboxDetails.provider) {
      if (Object.keys(providerBrandIconMap).includes(inboxDetails.provider)) {
        icon = providerBrandIconMap[inboxDetails.provider];
      }
    }

    if (
      type === INBOX_TYPES.TWILIO &&
      inboxDetails.medium === TWILIO_CHANNEL_MEDIUM.WHATSAPP
    ) {
      icon = channelTypeBrandIconMap['Channel::Whatsapp'];
    }

    return icon ?? null;
  });
}
