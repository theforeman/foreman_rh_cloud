import React from 'react';
import PropTypes from 'prop-types';
import { Switch } from '@patternfly/react-core';
import { HelpLabel } from './HelpLabel';
import './SwitcherPF.scss';

const SwitcherPF = ({
  id,
  label,
  tooltip,
  isChecked,
  onChange,
  isDisabled,
}) => (
  <Switch
    className="foreman-rh-cloud-switcher"
    ouiaId="foreman-rh-cloud-switcher"
    id={`rh-cloud-switcher-${id}`}
    isChecked={isChecked}
    isDisabled={isDisabled}
    onChange={onChange}
    label={
      <span className="switcher-label">
        {label}
        <HelpLabel text={tooltip} id={id} className="switcher-help-label" />
      </span>
    }
  />
);

SwitcherPF.propTypes = {
  id: PropTypes.string.isRequired,
  label: PropTypes.string,
  tooltip: PropTypes.string,
  isChecked: PropTypes.bool,
  isDisabled: PropTypes.bool,
  onChange: PropTypes.func.isRequired,
};

SwitcherPF.defaultProps = {
  label: null,
  tooltip: null,
  isChecked: true,
  isDisabled: false,
};

export default SwitcherPF;
