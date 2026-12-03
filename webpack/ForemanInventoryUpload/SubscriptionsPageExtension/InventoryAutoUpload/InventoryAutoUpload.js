import React, { useEffect } from 'react';
import PropTypes from 'prop-types';
import {
  Content,
  ContentVariants,
  Popover,
  Button,
  FormGroup,
  Grid,
  GridItem,
  Title,
} from '@patternfly/react-core';
import { InfoAltIcon, CaretRightIcon } from '@patternfly/react-icons';
import { translate as __ } from 'foremanReact/common/I18n';
import { foremanUrl } from '../../../ForemanRhCloudHelpers';
import { useIopConfig } from '../../../common/Hooks/ConfigHooks';
import SwitcherPF4 from '../../../common/Switcher/SwitcherPF4';
import { settingsDict } from '../../Components/InventorySettings/AdvancedSetting/AdvancedSettingsConstants';
import InventorySettings from '../../Components/InventorySettings/InventorySettings';

const InventoryAutoUploadSwitcher = ({
  autoUploadEnabled,
  setSetting,
  getSettings,
}) => {
  const isIop = useIopConfig();
  useEffect(() => {
    getSettings();
  }, [getSettings]);
  const handleToggle = () =>
    setSetting({
      setting: settingsDict.autoUploadEnabled.name,
      value: !autoUploadEnabled,
    });
  return (
    <FormGroup>
      <Grid>
        <Title headingLevel="h3" size="lg" ouiaId="rh-cloud-inventory-title">
          {__('Red Hat Cloud Inventory')}
        </Title>
        <hr />
        <Grid hasGutter>
          <GridItem span={7}>
            <SwitcherPF4
              id="auto-upload"
              label={__('Inventory Auto Upload')}
              tooltip={__(
                'Enable automatic upload of your hosts inventory to the Red Hat cloud'
              )}
              isChecked={autoUploadEnabled}
              onChange={handleToggle}
            />
          </GridItem>
          <GridItem span={5}>
            <Popover
              headerContent={
                <strong>{__('Advanced Inventory Settings')}</strong>
              }
              bodyContent={<InventorySettings />}
              position="right"
            >
              <Button
                icon={<CaretRightIcon />}
                iconPosition="end"
                ouiaId="button-advanced-settings"
                variant="secondary"
                style={{ fontSize: 'small', marginTop: '-4px' }}
              >
                {__('Show Advanced Settings')}
              </Button>
            </Popover>
          </GridItem>
        </Grid>
        <br />
        <Grid>
          <GridItem span={12}>
            <Content component={ContentVariants.p} ouiaId="text-more-details">
              <InfoAltIcon /> {__('More details can be found in')}{' '}
              <Content
                ouiaId="text-details-link"
                component={ContentVariants.a}
                href={foremanUrl('/foreman_rh_cloud/inventory_upload')}
                target="_blank"
                rel="noopener noreferrer"
              >
                <strong>
                  {isIop ? __('Administer') : __('Insights')}
                  {' > '}
                  {__('Inventory Upload')}
                </strong>
              </Content>
            </Content>
          </GridItem>
        </Grid>
      </Grid>
    </FormGroup>
  );
};

InventoryAutoUploadSwitcher.propTypes = {
  autoUploadEnabled: PropTypes.bool,
  setSetting: PropTypes.func.isRequired,
  getSettings: PropTypes.func.isRequired,
};

InventoryAutoUploadSwitcher.defaultProps = {
  autoUploadEnabled: true,
};

export default InventoryAutoUploadSwitcher;
