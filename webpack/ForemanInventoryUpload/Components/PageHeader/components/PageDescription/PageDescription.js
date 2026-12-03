import React from 'react';
import { Content } from '@patternfly/react-core';
import { useSelector } from 'react-redux';

import { translate as __ } from 'foremanReact/common/I18n';
import { getDocsURL } from 'foremanReact/common/helpers';
import { FormattedMessage } from 'react-intl';
import { selectSubscriptionConnectionEnabled } from '../../../InventorySettings/InventorySettingsSelectors';

import { getSubscriptionServiceDocsUrl } from '../../../../ForemanInventoryHelpers';

export const PageDescription = () => {
  const subscriptionConnectionEnabled = useSelector(
    selectSubscriptionConnectionEnabled
  );

  return (
    <div id="inventory_page_description">
      <Content component="p" ouiaId="text-cloud-console">
        {__(
          'The Red Hat Hybrid Cloud Console provides a set of cloud services, including Red Hat Insights and Subscriptions, that provide predictive analysis, remediation of issues, and unified subscription reporting for this Foreman instance.'
        )}
      </Content>
      <Content component="p" ouiaId="text-inventory-upload">
        {__(
          'The Foreman inventory upload plugin automatically uploads Foreman host inventory data to the Inventory service of Insights, where it can also be used by the Subscriptions service for subscription reporting. If you use the Subscriptions service, enabling inventory uploads is required.'
        )}
      </Content>
      {subscriptionConnectionEnabled && (
        <Content component="p" ouiaId="text-enable-report">
          <FormattedMessage
            id="enable-upload-hint"
            defaultMessage={__(
              'To enable this reporting for all Foreman organizations, set {uploadButtonName} to on. The data will be reported automatically once per day.'
            )}
            values={{
              uploadButtonName: (
                <strong>{__('Automatic inventory upload')}</strong>
              ),
            }}
          />
        </Content>
      )}
      {subscriptionConnectionEnabled && (
        <Content component="p" ouiaId="text-restart-button">
          <FormattedMessage
            id="restart-button-hint"
            defaultMessage={__(
              'To manually upload the data for a specific organization, select an organization and click {restartButtonName}.'
            )}
            values={{
              restartButtonName: (
                <strong>{__('Generate and upload report')}</strong>
              ),
            }}
          />
        </Content>
      )}
      <Content component="p" ouiaId="text-minimal-data-collection">
        <FormattedMessage
          id="minimal-data-collection-message"
          defaultMessage={__(
            'Learn more about {minimalDataCollectionSetting}.'
          )}
          values={{
            minimalDataCollectionSetting: (
              <a
                href={getDocsURL(
                  'Managing_Hosts',
                  'setting-minimal-data-collection'
                )}
                target="_blank"
                rel="noopener noreferrer"
              >
                {__('setting minimal data collection')}
              </a>
            ),
          }}
        />
      </Content>
      <Content component="p" ouiaId="text-more-info-subscription">
        {__('For more information about the Subscriptions service, see:')}
        &nbsp;
        <a
          href={getSubscriptionServiceDocsUrl()}
          target="_blank"
          rel="noopener noreferrer"
        >
          {__('About subscription watch')}
        </a>
      </Content>
      <Content component="p" ouiaId="text-more-info-insights">
        {__('For more information about Insights and Cloud Connector, see:')}
        &nbsp;
        <a
          href="https://console.redhat.com/security/insights/"
          target="_blank"
          rel="noopener noreferrer"
        >
          {__('Red Hat Insights Data and Application Security')}
        </a>
      </Content>
    </div>
  );
};

export default PageDescription;
