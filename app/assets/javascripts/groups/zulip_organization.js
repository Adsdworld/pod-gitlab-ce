import axios from '~/lib/utils/axios_utils';
import Poll from '~/lib/utils/poll';

export const initZulipOrganization = () => {
  const element = document.querySelector('.js-zulip-organization[data-endpoint]');

  if (!element) {
    return null;
  }

  const poll = new Poll({
    resource: { fetch: () => axios.get(element.dataset.endpoint) },
    method: 'fetch',
    successCallback: ({ data }) => {
      const next = new DOMParser().parseFromString(data, 'text/html').body.firstElementChild;

      if (next && !next.dataset.endpoint) {
        element.replaceWith(next);
      }
    },
    errorCallback: () => {},
  });

  poll.makeRequest();

  return poll;
};
