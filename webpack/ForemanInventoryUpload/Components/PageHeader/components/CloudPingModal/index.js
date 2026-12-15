/* eslint-disable camelcase */
import React, { useCallback, useEffect, useState } from 'react';
import PropTypes from 'prop-types';
import { useDispatch, useSelector } from 'react-redux';
import { Table, Tbody, Tr, Td } from '@patternfly/react-table';
import {
  Card,
  CardTitle,
  CardBody,
  Spinner,
  Content,
  Icon,
  Modal,
  ModalBody,
  ModalHeader,
  ModalVariant,
} from '@patternfly/react-core';
import {
  CheckCircleIcon,
  ExclamationCircleIcon,
} from '@patternfly/react-icons';
import { get } from 'foremanReact/redux/API';
import { translate as __, sprintf } from 'foremanReact/common/I18n';
import { STATUS } from 'foremanReact/constants';
import { selectAPIStatus } from 'foremanReact/redux/API/APISelectors';
import { inventoryUrl } from '../../../../ForemanInventoryHelpers';

export const API_KEY = 'CLOUD_PING';

const CloudPingModal = ({ title, isOpen, toggle }) => {
  const [certAuths, setCertAuths] = useState([]);
  const dispatch = useDispatch();
  const status = useSelector(state => selectAPIStatus(state, API_KEY));
  const isPending = status === STATUS.PENDING;

  const handleSuccess = useCallback(
    ({
      data: {
        ping: { cert_auth = [] },
      },
    }) => {
      setCertAuths(cert_auth);
    },
    []
  );

  useEffect(() => {
    isOpen &&
      dispatch(
        get({
          key: API_KEY,
          url: inventoryUrl('status'),
          handleSuccess,
        })
      );
  }, [isOpen, dispatch, handleSuccess]);

  return (
    <>
      <Modal
        id="cloud-ping-modal"
        ouiaId="cloud-ping-modal"
        appendTo={document.getElementsByClassName('react-container')[0]}
        variant={ModalVariant.large}
        isOpen={isOpen}
        onClose={toggle}
        aria-labelledby="cloud-ping-modal-title"
      >
        <ModalHeader title={title} labelId="cloud-ping-modal-title" />
        <ModalBody>
          <Card className="certs-status" ouiaId="card-org-status">
            <CardTitle>{__('Organization status')}</CardTitle>
            <CardBody>
              <Content component="p" ouiaId="text-description">
                {__('Displays manifest statuses per accessible organizations.')}
              </Content>
              {isPending ? (
                <Spinner size="xl" />
              ) : (
                <>
                  <Content
                    component="p"
                    className="pull-right"
                    ouiaId="text-org-count"
                  >
                    {sprintf(__('%s organizations'), certAuths.length)}
                  </Content>
                  <Table
                    aria-label="Organization status"
                    ouiaId="simple-table"
                    variant="compact"
                    borders={false}
                  >
                    <Tbody>
                      {certAuths.map((cert, idx) => (
                        <Tr
                          key={cert.org_name || idx}
                          ouiaId={`org-status-row-${idx}`}
                        >
                          <Td dataLabel={__('Organization')}>
                            <StatusIcon
                              isPending={isPending}
                              authStatus={cert}
                            />{' '}
                            {cert.org_name} {cert.error}
                          </Td>
                        </Tr>
                      ))}
                    </Tbody>
                  </Table>
                </>
              )}
            </CardBody>
          </Card>
        </ModalBody>
      </Modal>
    </>
  );
};

const StatusIcon = ({ isPending, authStatus }) => {
  if (isPending) return <Spinner size="sm" />;
  if (authStatus.success)
    return (
      <Icon status="success">
        <CheckCircleIcon />
      </Icon>
    );
  if (authStatus.error)
    return (
      <Icon status="danger">
        <ExclamationCircleIcon />
      </Icon>
    );
  return <Spinner size="sm" />;
};

StatusIcon.propTypes = {
  isPending: PropTypes.bool,
  authStatus: PropTypes.shape({
    success: PropTypes.oneOfType([PropTypes.string, PropTypes.bool]),
    error: PropTypes.oneOfType([PropTypes.string, PropTypes.bool]),
  }),
};

StatusIcon.defaultProps = {
  isPending: true,
  authStatus: {},
};

CloudPingModal.propTypes = {
  title: PropTypes.string.isRequired,
  isOpen: PropTypes.bool.isRequired,
  toggle: PropTypes.func.isRequired,
};

export default CloudPingModal;
