import MockAdapter from 'axios-mock-adapter';
import waitForPromises from 'helpers/wait_for_promises';
import { initZulipOrganization } from '~/groups/zulip_organization';
import axios from '~/lib/utils/axios_utils';
import { HTTP_STATUS_OK } from '~/lib/utils/http_status';

describe('initZulipOrganization', () => {
  let mock;

  beforeEach(() => {
    mock = new MockAdapter(axios);
    document.body.innerHTML = '<div class="js-zulip-organization" data-endpoint="/zulip">pending</div>';
  });

  afterEach(() => {
    mock.restore();
  });

  it('replaces the block once the organization is no longer pending', async () => {
    mock.onGet('/zulip').reply(HTTP_STATUS_OK, '<div class="js-zulip-organization">ready</div>');

    initZulipOrganization();
    await waitForPromises();

    expect(document.body.textContent).toBe('ready');
  });
});
