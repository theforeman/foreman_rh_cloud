import { useEffect, useState } from 'react';

/**
 * Browser tab title from an iframe TITLE message.
 * Host-details iframes do not use this hook, so they leave the host title in place.
 *
 * @param {Object} options
 * @param {React.RefObject} options.iframeRef
 * @param {string} [options.titleMessageType]
 * @returns {string}
 */
export const useIopIframeDocumentTitle = ({ iframeRef, titleMessageType }) => {
  const [title, setTitle] = useState('');

  useEffect(() => {
    if (!titleMessageType) {
      return undefined;
    }

    const handleMessage = event => {
      if (event.origin !== window.location.origin) {
        return;
      }

      if (event.data?.type !== titleMessageType) {
        return;
      }

      const iframeWindow = iframeRef.current?.contentWindow;
      if (!iframeWindow || event.source !== iframeWindow) {
        return;
      }

      const nextTitle = event.data.payload?.title;
      if (typeof nextTitle === 'string' && nextTitle) {
        setTitle(nextTitle);
      }
    };

    window.addEventListener('message', handleMessage);

    return () => window.removeEventListener('message', handleMessage);
  }, [iframeRef, titleMessageType]);

  return title;
};
