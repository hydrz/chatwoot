/* global axios */
import ApiClient from '../ApiClient';

class WhatsappLinkedDeviceInboxes extends ApiClient {
  constructor() {
    super('whatsapp_linked_device_inboxes', { accountScoped: true });
  }

  create({ name }) {
    return axios.post(this.url, { name });
  }

  getConnection(inboxId) {
    return axios.get(`${this.url}/${inboxId}/connection`);
  }

  reconnect(inboxId) {
    return axios.post(`${this.url}/${inboxId}/reconnect`);
  }

  disconnect(inboxId) {
    return axios.delete(`${this.url}/${inboxId}/connection`);
  }
}

export default new WhatsappLinkedDeviceInboxes();
