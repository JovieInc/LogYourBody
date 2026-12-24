import type { CampaignBrief, RecordLine, RotationVariant } from '@jovie/campaign';

const DOGS = [
  { id: 'golden', label: 'Golden retriever' },
  { id: 'bulldog', label: 'Bulldog' },
  { id: 'greyhound', label: 'Greyhound' },
] as const;

/** Each dog uses only its own three photos. Swap a file to replace a slot. */
const rotation: RotationVariant[] = DOGS.map(({ id, label }) => ({
  id,
  label,
  photos: [1, 2, 3].map((n) => ({
    id: `${id}-${n}`,
    src: `/marketing/campaigns/log-your-body/${id}-${n}.jpg`,
    alt: `${label} asleep on a couch`,
  })),
}));

const dog = (status: string): RecordLine[] => [
  { label: 'Subject', value: 'Your dog' },
  { label: 'Status', value: status },
  { label: 'Location', value: 'Couch, left side' },
];

/**
 * Internal brief (never ad copy): "Life gets better when you track what you look
 * like: you can't change what you don't measure, and the gap is between what I
 * say I want and what I actually do each day."
 *
 * `headline` is the one shared field: slide 5 and the draft page headline both
 * read it. Slide 6 is the brand pack's fixed end slide.
 */
export const LOG_YOUR_BODY_DOG_BRIEF: CampaignBrief = {
  id: 'log-your-body-dog',
  brand: 'LogYourBody',
  who: 'Adults who say they want to look different but have no record of themselves',
  moment: 'Morning, phone in hand, photographing the dog again',
  lost: 'An honest record of their own progress',
  opposite: 'Seeing themselves as clearly as they see their dog',
  outcome: 'A private progress photo timeline they actually keep',
  headline: ['Your dog has', 'better progress', 'photos than you.'],
  facts: ['progress-photos', 'private-timeline', 'body-metrics'],
  slides: [
    { kind: 'record', photo: 0, time: '7:02 AM', lines: dog('Asleep') },
    { kind: 'record', photo: 1, time: '7:03 AM', lines: dog('Still asleep') },
    { kind: 'record', photo: 2, time: '7:03 AM', lines: dog('Blinked') },
    {
      kind: 'record',
      photo: null,
      time: null,
      lines: [
        { label: 'Subject', value: 'You' },
        { label: 'Status', value: 'Unknown' },
      ],
    },
    { kind: 'message' },
    { kind: 'end' },
  ],
  page: {
    sections: [
      {
        id: 'progress-photos',
        heading: 'Progress photos',
        body: 'Take a private photo in the same light and pose, and see it beside your weight and body composition.',
      },
      {
        id: 'private-timeline',
        heading: 'Only for you',
        body: 'Your photos stay in a private timeline. No feed, no followers, no comparison.',
      },
    ],
  },
  button: { label: 'Request early access', hrefKind: 'waitlist' },
  rotation,
};
