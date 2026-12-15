import React from 'react';
import PropTypes from 'prop-types';
import { EmptyState, EmptyStateVariant, Spinner } from '@patternfly/react-core';
import { ExclamationCircleIcon, CheckIcon } from '@patternfly/react-icons';

import { STATUS } from 'foremanReact/constants';
import { translate as __, sprintf } from 'foremanReact/common/I18n';

const TableEmptyState = ({ status, error, rowsLength }) => {
  switch (status) {
    case STATUS.PENDING:
      return (
        <EmptyState
          headingLevel="h2"
          icon={Spinner}
          titleText={__('Loading')}
          variant={EmptyStateVariant.sm}
        />
      );
    case STATUS.ERROR:
      return (
        <EmptyState
          headingLevel="h2"
          icon={ExclamationCircleIcon}
          status="danger"
          titleText={sprintf(
            __('The server returned the following error: %s'),
            error
          )}
          variant={EmptyStateVariant.sm}
        />
      );
    case STATUS.RESOLVED:
      if (rowsLength > 0) return null;
      return (
        <EmptyState
          headingLevel="h2"
          icon={CheckIcon}
          status="success"
          titleText={__('There are no recommendations for your hosts')}
          variant={EmptyStateVariant.lg}
        />
      );
    default:
      return null;
  }
};

TableEmptyState.propTypes = {
  status: PropTypes.string,
  error: PropTypes.string,
  rowsLength: PropTypes.number,
};

TableEmptyState.defaultProps = {
  status: '',
  error: '',
  rowsLength: 0,
};

export default TableEmptyState;
