import axios from '~/lib/utils/axios_utils';
import Poll from '~/lib/utils/poll';

export const initAgentFleet = () => {
  const element = document.querySelector('.js-agent-fleet[data-endpoint]');

  if (!element) {
    return null;
  }

  let current = element;

  const poll = new Poll({
    resource: { fetch: () => axios.get(element.dataset.endpoint) },
    method: 'fetch',
    successCallback: ({ data }) => {
      const next = new DOMParser().parseFromString(data, 'text/html').body.firstElementChild;

      if (next) {
        current.replaceWith(next);
        current = next;
      }
    },
    errorCallback: () => {},
  });

  poll.makeRequest();

  return poll;
};
