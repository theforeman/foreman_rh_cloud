import React from 'react';
import { EmptyState, EmptyStateVariant } from '@patternfly/react-core';
import { OutlinedMehIcon } from '@patternfly/react-icons';
import { translate as __ } from 'foremanReact/common/I18n';
import './emptyResults.scss';

const inventoryEmptyResults = () => (
  <EmptyState
    headingLevel="h2"
    icon={OutlinedMehIcon}
    titleText={__("Oops! Couldn't find organization that matches your query")}
    variant={EmptyStateVariant.lg}
  />
);

export default inventoryEmptyResults;
