import { mutations } from '../index';
import types from '../../../mutation-types';

describe('#mutations', () => {
  describe('#ADD_MESSAGE WhatsApp reply window', () => {
    const makeState = () => ({
      selectedChatId: 11,
      allConversations: [
        {
          id: 11,
          messages: [],
          last_incoming_message_at: 1000,
          timestamp: 1000,
          unread_count: 0,
        },
      ],
    });

    it('renews the window when a newer public incoming message arrives', () => {
      const state = makeState();
      mutations[types.ADD_MESSAGE](state, {
        id: 101,
        conversation_id: 11,
        message_type: 0,
        private: false,
        created_at: 2000,
      });
      expect(state.allConversations[0].last_incoming_message_at).toBe(2000);
    });

    it('does not renew the window for outgoing, private or older messages', () => {
      const state = makeState();
      mutations[types.ADD_MESSAGE](state, {
        id: 102,
        conversation_id: 11,
        message_type: 1,
        private: false,
        created_at: 3000,
      });
      mutations[types.ADD_MESSAGE](state, {
        id: 103,
        conversation_id: 11,
        message_type: 0,
        private: true,
        created_at: 4000,
      });
      mutations[types.ADD_MESSAGE](state, {
        id: 104,
        conversation_id: 11,
        message_type: 0,
        private: false,
        created_at: 900,
      });
      expect(state.allConversations[0].last_incoming_message_at).toBe(1000);
    });

    it('preserves newer inbound timestamp after a stale conversation list response', () => {
      const state = makeState();
      state.allConversations[0].last_incoming_message_at = 2000;
      mutations[types.SET_ALL_CONVERSATION](state, [
        {
          id: 11,
          last_incoming_message_at: 1000,
          messages: [],
        },
      ]);
      expect(state.allConversations[0].last_incoming_message_at).toBe(2000);
    });
  });

  describe('#UPDATE_MESSAGE_CALL_STATUS', () => {
    it('does nothing if conversation is not found', () => {
      const state = { allConversations: [] };
      mutations[types.UPDATE_MESSAGE_CALL_STATUS](state, {
        conversationId: 1,
        callStatus: 'ringing',
        callSid: 'CA123',
      });
      expect(state.allConversations).toEqual([]);
    });

    it('does nothing if no matching voice call message exists', () => {
      const state = {
        allConversations: [
          { id: 1, messages: [{ id: 1, content_type: 'text' }] },
        ],
      };
      mutations[types.UPDATE_MESSAGE_CALL_STATUS](state, {
        conversationId: 1,
        callStatus: 'ringing',
        callSid: 'CA123',
      });
      expect(state.allConversations[0].messages[0]).toEqual({
        id: 1,
        content_type: 'text',
      });
    });

    it('updates only the voice call message matching the given callSid', () => {
      const state = {
        allConversations: [
          {
            id: 1,
            messages: [
              {
                id: 1,
                content_type: 'voice_call',
                call: { provider_call_id: 'CA111', status: 'ringing' },
              },
              {
                id: 2,
                content_type: 'voice_call',
                call: { provider_call_id: 'CA222', status: 'ringing' },
              },
            ],
          },
        ],
      };
      mutations[types.UPDATE_MESSAGE_CALL_STATUS](state, {
        conversationId: 1,
        callStatus: 'in-progress',
        callSid: 'CA111',
      });
      expect(state.allConversations[0].messages[0].call.status).toBe(
        'in-progress'
      );
      expect(state.allConversations[0].messages[1].call.status).toBe('ringing');
    });

    it('preserves existing call fields when updating status', () => {
      const state = {
        allConversations: [
          {
            id: 1,
            messages: [
              {
                id: 1,
                content_type: 'voice_call',
                call: {
                  provider_call_id: 'CA123',
                  status: 'ringing',
                  direction: 'incoming',
                  duration_seconds: null,
                },
              },
            ],
          },
        ],
      };
      mutations[types.UPDATE_MESSAGE_CALL_STATUS](state, {
        conversationId: 1,
        callStatus: 'in-progress',
        callSid: 'CA123',
      });
      expect(state.allConversations[0].messages[0].call).toEqual({
        provider_call_id: 'CA123',
        status: 'in-progress',
        direction: 'incoming',
        duration_seconds: null,
      });
    });

    it('handles empty messages array', () => {
      const state = {
        allConversations: [{ id: 1, messages: [] }],
      };
      mutations[types.UPDATE_MESSAGE_CALL_STATUS](state, {
        conversationId: 1,
        callStatus: 'ringing',
        callSid: 'CA123',
      });
      expect(state.allConversations[0].messages).toEqual([]);
    });

    it('does nothing if matching message has no call object yet', () => {
      const state = {
        allConversations: [
          {
            id: 1,
            messages: [
              {
                id: 1,
                content_type: 'voice_call',
                call: { provider_call_id: 'CA-OTHER' },
              },
            ],
          },
        ],
      };
      mutations[types.UPDATE_MESSAGE_CALL_STATUS](state, {
        conversationId: 1,
        callStatus: 'completed',
        callSid: 'CA-MISSING',
      });
      expect(state.allConversations[0].messages[0].call).toEqual({
        provider_call_id: 'CA-OTHER',
      });
    });
  });
});
