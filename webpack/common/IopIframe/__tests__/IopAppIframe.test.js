import React from 'react';
import { act, fireEvent, render, waitFor } from '@testing-library/react';
import { MemoryRouter, Route } from 'react-router-dom';
import IopAppIframe from '../IopAppIframe';

const mockHistoryPush = jest.fn();

jest.mock('react-router-dom', () => ({
  ...jest.requireActual('react-router-dom'),
  useHistory: () => ({
    push: mockHistoryPush,
  }),
}));

jest.mock('foremanReact/Root/Context/ForemanContext', () => ({
  useForemanContext: () => ({
    metadata: {
      permissions: new Set(['view_hosts']),
    },
  }),
  useForemanPermissions: () => new Set(['view_hosts']),
}));

const mockPostChrome = jest.fn();
jest.mock('../postIopChromeToIframe', () => ({
  postIopChromeToIframe: (...args) => mockPostChrome(...args),
}));

const routePrefix = '/foreman_rh_cloud/insights_example';

const defaultProps = {
  appName: 'Example',
  iframeSrc: 'https://example.test/assets/apps/example/index.html',
  getAppRoute: pathname =>
    pathname.startsWith(routePrefix)
      ? pathname.slice(routePrefix.length).replace(/^\//, '') || 'dashboard'
      : 'dashboard',
  getForemanPath: appRoute => `${routePrefix}/${appRoute}`,
  defaultAppRoute: 'dashboard',
  readyMessageType: 'IOP_EXAMPLE_READY',
  navigateMessageType: 'IOP_EXAMPLE_NAVIGATE',
  className: 'example-iframe',
  testId: 'example-iframe',
};

describe('IopAppIframe', () => {
  const originalTitle = document.title;

  beforeEach(() => {
    jest.clearAllMocks();
    document.title = originalTitle;
  });

  it('posts chrome context derived from the Foreman pathname', () => {
    const { getByTestId } = render(
      <MemoryRouter initialEntries={[`${routePrefix}/cves`]}>
        <Route path="*">
          <IopAppIframe {...defaultProps} />
        </Route>
      </MemoryRouter>
    );

    fireEvent.load(getByTestId('example-iframe'));

    expect(mockPostChrome).toHaveBeenCalledWith(
      expect.anything(),
      expect.objectContaining({
        appRoute: 'cves',
        pathname: `${routePrefix}/cves`,
      })
    );
  });

  it('pushes Foreman path when the iframe sends NAVIGATE', () => {
    render(
      <MemoryRouter initialEntries={[`${routePrefix}/dashboard`]}>
        <Route path="*">
          <IopAppIframe {...defaultProps} />
        </Route>
      </MemoryRouter>
    );

    window.dispatchEvent(
      new MessageEvent('message', {
        origin: window.location.origin,
        data: {
          type: 'IOP_EXAMPLE_NAVIGATE',
          payload: { appRoute: 'cves/cve-1' },
        },
      })
    );

    expect(mockHistoryPush).toHaveBeenCalledWith(`${routePrefix}/cves/cve-1`);
  });

  it('sets the browser title from a TITLE message sent by the iframe', async () => {
    const { getByTestId } = render(
      <MemoryRouter initialEntries={[`${routePrefix}/dashboard`]}>
        <Route path="*">
          <IopAppIframe
            {...defaultProps}
            iframeSrc={`${window.location.origin}/assets/apps/example/index.html`}
            titleMessageType="IOP_EXAMPLE_TITLE"
          />
        </Route>
      </MemoryRouter>
    );
    const iframe = getByTestId('example-iframe');

    act(() => {
      window.dispatchEvent(
        new MessageEvent('message', {
          origin: window.location.origin,
          source: iframe.contentWindow,
          data: {
            type: 'IOP_EXAMPLE_TITLE',
            payload: { title: 'Reports' },
          },
        })
      );
    });

    await waitFor(() => {
      expect(document.title).toBe('Reports');
    });
  });

  it('ignores a TITLE message that did not come from the iframe', () => {
    render(
      <MemoryRouter initialEntries={[`${routePrefix}/dashboard`]}>
        <Route path="*">
          <IopAppIframe
            {...defaultProps}
            titleMessageType="IOP_EXAMPLE_TITLE"
          />
        </Route>
      </MemoryRouter>
    );

    window.dispatchEvent(
      new MessageEvent('message', {
        origin: window.location.origin,
        source: window,
        data: {
          type: 'IOP_EXAMPLE_TITLE',
          payload: { title: 'Not from iframe' },
        },
      })
    );

    expect(document.title).not.toBe('Not from iframe');
  });
});
