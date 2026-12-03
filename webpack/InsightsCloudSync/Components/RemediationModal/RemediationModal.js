/* eslint-disable react-hooks/exhaustive-deps */
import React, { useEffect } from 'react';
import Immutable from 'seamless-immutable';
import PropTypes from 'prop-types';
import { Table, Tbody, Td, Th, Thead, Tr } from '@patternfly/react-table';
import {
  Button,
  Modal,
  ModalBody,
  ModalFooter,
  ModalHeader,
  ModalVariant,
} from '@patternfly/react-core';
import { isEmpty, noop } from 'lodash';
import { STATUS } from 'foremanReact/constants';
import { translate as __ } from 'foremanReact/common/I18n';
import { columns } from './RemediationTableConstants';
import { modifyRows } from './RemediationHelpers';
import RemediationModalFooter from './RemediationModalFooter';
import TableEmptyState from '../../../common/table/EmptyState';
import './RemediationModal.scss';
import { useIopConfig } from '../../../common/Hooks/ConfigHooks';

// Sample iopData:
// const iopTestData = Immutable([
//   {
//     hostid: 'sample-insights-host-id',
//     host_name: 'advisor-test.local',
//     rulename: 'hardening_cryptopol_krb5|NO_CPOL_KRB5',
//     resolutions: [
//       {
//         description: 'Remove manual crypto-policies',
//         id: 'fix',
//         needs_reboot: true,
//         resolution_risk: 1,
//       },
//     ],
//     rebootable: true,
//     description: 'Decreased security: krb5 crypto-policies overridden',
//   },
//   {
//     hostid: 'sample-insights-host-id',
//     host_name: 'advisor-test.local',
//     rulename: 'hardening_logging_auditd|HARDENING_LOGGING_5_AUDITD',
//     resolutions: [
//       {
//         description: 'Install and enable auditd',
//         id: 'fix',
//         needs_reboot: false,
//         resolution_risk: 1,
//       },
//     ],
//     rebootable: false,
//     description: 'Decreased security: auditd not running',
//   },
// ]);

const RemediationModal = ({
  iopData,
  selectedIds,
  fetchRemediations,
  remediations,
  status,
  error,
  isAllSelected,
  query,
  isDisabled,
}) => {
  const iopRows = Immutable(iopData ?? []).map(recommendation => ({
    id: recommendation.rulename,
    host_id: recommendation.hostid,
    hostname: recommendation.host_name,
    title: recommendation.description,
    resolutions: recommendation.resolutions ?? [],
    reboot: recommendation.rebootable,
  }));

  const [open, setOpen] = React.useState(false);
  const [resolutions, setResolutions] = React.useState([]);
  const [hostsIds, setHostsIds] = React.useState([]);
  const [rows, setRows] = React.useState([]);
  const toggleModal = () => setOpen(prevValue => !prevValue);

  const isIop = useIopConfig();
  useEffect(() => {
    // only fetch for Hosted. IoP provides via props.
    if (!isIop && open)
      fetchRemediations({ selectedIds, isAllSelected, query });
  }, [open]);

  useEffect(() => {
    let modifiedRows;
    if (isIop) {
      modifiedRows = modifyRows(iopRows, setResolutions, setHostsIds, true);
    } else {
      modifiedRows =
        status === STATUS.PENDING
          ? []
          : modifyRows(remediations, setResolutions, setHostsIds, false);
    }
    setRows(modifiedRows);
  }, [remediations, status, iopData, isIop]);

  return (
    <React.Fragment>
      <Button
        ouiaId="button-remediate"
        variant="primary"
        isDisabled={isDisabled || isEmpty(selectedIds)}
        onClick={() => {
          toggleModal();
        }}
      >
        {__('Remediate')}
      </Button>{' '}
      <Modal
        id="remediation-modal"
        ouiaId="remediation-modal"
        appendTo={document.body}
        variant={ModalVariant.large}
        isOpen={open}
        onClose={toggleModal}
        aria-labelledby="remediation-modal-title"
      >
        <ModalHeader
          title={__('Remediation summary')}
          labelId="remediation-modal-title"
        />
        <ModalBody>
          <Table
            className="remediations-table"
            ouiaId="remediations-table"
            aria-label="remediations Table"
          >
            <Thead>
              <Tr ouiaId="remediations-table-head-row">
                {columns.map(column => (
                  <Th key={column.id} width={column.width}>
                    {column.title}
                  </Th>
                ))}
              </Tr>
            </Thead>
            <Tbody>
              {rows.map(row => (
                <Tr key={row.id} ouiaId={`remediations-row-${row.id}`}>
                  {columns.map(column => {
                    const value = row[column.id];
                    return (
                      <Td key={`${row.id}-${column.id}`}>
                        {column.formatter ? column.formatter(value) : value}
                      </Td>
                    );
                  })}
                </Tr>
              ))}
            </Tbody>
          </Table>
          <TableEmptyState
            status={status}
            error={error}
            rowsLength={rows.length}
          />
        </ModalBody>
        <ModalFooter>
          <RemediationModalFooter
            toggleModal={toggleModal}
            resolutions={resolutions}
            hostsIds={hostsIds}
            isIop={isIop}
          />
        </ModalFooter>
      </Modal>
    </React.Fragment>
  );
};

RemediationModal.propTypes = {
  iopData: PropTypes.arrayOf(
    PropTypes.shape({
      hostid: PropTypes.string,
      host_name: PropTypes.string,
      rulename: PropTypes.string,
      resolutions: PropTypes.array,
      rebootable: PropTypes.bool,
      description: PropTypes.string,
    })
  ),
  selectedIds: PropTypes.shape({}),
  fetchRemediations: PropTypes.func,
  remediations: PropTypes.array,
  status: PropTypes.string,
  error: PropTypes.string,
  isAllSelected: PropTypes.bool,
  query: PropTypes.string,
  isDisabled: PropTypes.bool,
};

RemediationModal.defaultProps = {
  iopData: null,
  selectedIds: {},
  fetchRemediations: noop,
  remediations: [],
  status: null,
  error: null,
  isAllSelected: false,
  query: null,
  isDisabled: false,
};

export default RemediationModal;
